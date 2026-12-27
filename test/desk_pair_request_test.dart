import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/link/desk/desk_pair_request.dart';

import 'support/desk_devices_shell.dart';

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  final mia = deskPhone(1, 'Kitchen phone');
  Finder key(String name) => find.byKey(ValueKey(name));
  const allow = 'link-pair-request-allow';
  const deny = 'link-pair-request-deny';

  Future<DeskDevicesShell> ask(
    WidgetTester tester, {
    String name = 'Hall phone',
    String deviceId = 'phone-2',
    Size size = const Size(1280, 800),
    bool still = false,
    bool rtl = false,
    bool mornye = false,
    Locale? locale,
    double textScale = 1,
    bool asPlace = true,
    int turns = 40,
  }) async {
    final shell = DeskDevicesShell(tester);
    await shell.open(
      size: size,
      still: still,
      rtl: rtl,
      locale: locale,
      mornye: mornye,
      textScale: textScale,
      island: textScale < 1.3,
      devices: [mia],
      asPlace: asPlace,
    );
    shell.backend.pairRequest(
      LinkPairRequestAsked(
        requestId: 'r1',
        deviceId: deviceId,
        name: name,
        platform: 'android',
        address: '192.0.2.41',
        code: '274915',
        expiresMs: DateTime.now().millisecondsSinceEpoch + 60000,
      ),
    );
    await shell.settle(turns);
    return shell;
  }

  List<bool> answers(DeskDevicesShell shell) => [
    for (final answer in shell.backend.pairAnswers) answer.allow,
  ];

  testWidgets('names the phone, its address and its shapes, wherever the app '
      'is', (tester) async {
    final handle = tester.ensureSemantics();
    final shell = await ask(tester, asPlace: false);
    expect(find.byType(DeskPairRequest), findsOneWidget);
    expect(find.text('Allow Hall phone?'), findsOneWidget);
    expect(find.textContaining('192.0.2.41'), findsOneWidget);
    expect(find.bySemanticsLabel('2 7 4 9 1 5'), findsOneWidget);
    await shell.leave();
    handle.dispose();
  });

  testWidgets('Enter at once denies and never allows', (tester) async {
    final shell = await ask(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await shell.settle();
    expect(answers(shell), [false]);
    expect(find.byType(DeskPairRequest), findsNothing);
    await shell.leave();
  });

  testWidgets('keys that were on their way allow nothing', (tester) async {
    final shell = await ask(tester, turns: 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await shell.settle(5);
    expect(answers(shell), isNot(contains(true)));
    await shell.leave();
    expect(answers(shell), isNot(contains(true)));
  });

  testWidgets('Escape denies', (tester) async {
    final shell = await ask(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await shell.settle();
    expect(answers(shell), [false]);
    await shell.leave();
  });

  testWidgets('a click outside answers nothing', (tester) async {
    final shell = await ask(tester);
    await tester.tapAt(const Offset(30, 400));
    await shell.settle();
    expect(answers(shell), isEmpty);
    expect(find.byType(DeskPairRequest), findsOneWidget);
    await tester.tap(key(deny));
    await shell.settle();
    expect(answers(shell), [false]);
    await shell.leave();
  });

  testWidgets('a click allows once', (tester) async {
    final shell = await ask(tester);
    await tester.tap(key(allow));
    await tester.pump(const Duration(milliseconds: 100));
    // The answer is given: neither key nor click changes it.
    await tester.tap(key(deny), warnIfMissed: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await shell.settle(120);
    expect(answers(shell), [true]);
    expect(find.byType(DeskPairRequest), findsNothing);
    await shell.leave();
  });

  testWidgets('Tab and then Enter allows', (tester) async {
    final shell = await ask(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await shell.settle(120);
    expect(answers(shell), [true]);
    await shell.leave();
  });

  testWidgets('a request that ends closes the question unanswered', (
    tester,
  ) async {
    final shell = await ask(tester);
    shell.backend.pairRequest(const LinkPairRequestEnded('r1'));
    await shell.settle();
    expect(find.byType(DeskPairRequest), findsNothing);
    expect(answers(shell), isEmpty);
    await shell.leave();
  });

  testWidgets('allowing a request that is gone says so', (tester) async {
    final shell = await ask(tester);
    shell.backend.pairAnswered = false;
    await tester.tap(key(allow));
    await shell.settle(40);
    expect(find.text('The request is no longer waiting.'), findsOneWidget);
    await shell.leave();
  });

  testWidgets('a paired phone that asks again says what it replaces', (
    tester,
  ) async {
    final shell = await ask(tester, deviceId: 'phone-1');
    expect(find.textContaining('Kitchen phone'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(DeskPairRequest),
        matching: find.textContaining('Kitchen phone'),
      ),
      findsOneWidget,
    );
    await shell.leave();
  });

  testWidgets('a hostile name is cut and changes nothing around it', (
    tester,
  ) async {
    final shell = await ask(
      tester,
      name:
          'Safe \u202E\u2066 phone\n\nPress Enter now to allow it, everything '
          'is fine ${'really ' * 40}',
    );
    expect(tester.takeException(), isNull);
    final title = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(DeskPairRequest),
            matching: find.byType(Text),
          ),
        )
        .first;
    expect(title.data, startsWith('Allow Safe'));
    expect(title.data, endsWith('?'));
    expect(title.data!.length, lessThan(48));
    expect(title.data, isNot(contains('\n')));
    expect(title.data, isNot(contains('\u202E')));
    expect(title.maxLines, 2);
    expect(key(deny).hitTestable(), findsOneWidget);
    expect(key(allow).hitTestable(), findsOneWidget);
    await shell.leave();
  });

  testWidgets('fits every window, language and size of text', (tester) async {
    for (final (size, locale, rtl, text) in [
      (const Size(1280, 800), const Locale('de'), false, 1.0),
      (const Size(900, 640), const Locale('ru'), true, 1.15),
      (const Size(420, 720), const Locale('de'), false, 1.0),
      (const Size(1000, 420), const Locale('fr'), true, 1.0),
      (const Size(1280, 800), const Locale('de'), false, 1.5),
      (const Size(420, 720), const Locale('de'), true, 1.5),
      (const Size(1000, 420), null, false, 1.5),
    ]) {
      final shell = await ask(
        tester,
        size: size,
        locale: locale,
        rtl: rtl,
        textScale: text,
        deviceId: 'phone-1',
      );
      expect(tester.takeException(), isNull, reason: '$size $locale');
      expect(key(deny).hitTestable(), findsOneWidget, reason: '$size');
      expect(key(allow).hitTestable(), findsOneWidget, reason: '$size');
      await shell.leave();
    }
  });

  testWidgets('reduced motion answers at once', (tester) async {
    final shell = await ask(tester, still: true);
    await tester.tap(key(allow));
    await tester.pump();
    expect(answers(shell), [true]);
    await shell.leave();
  });

  testWidgets('the Mornye style keeps its own dialog', (tester) async {
    final shell = await ask(tester, mornye: true, asPlace: false);
    expect(find.byType(DeskPairRequest), findsNothing);
    expect(find.textContaining('Hall phone'), findsWidgets);
    await shell.leave();
  });
}
