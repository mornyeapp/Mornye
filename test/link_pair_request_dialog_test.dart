import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/link/link_pair_request_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_desktop_fakes.dart';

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

  /// The app root on desktop: the running host and the request notices.
  Future<void> pumpApp(WidgetTester tester) async {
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
            ref.listen(linkPairRequestNoticesProvider, (_, _) {});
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
    await settle(tester);
  }

  LinkPairRequestAsked asked({
    String requestId = 'r1',
    String name = 'Pixel',
    int? expiresMs,
  }) => LinkPairRequestAsked(
    requestId: requestId,
    deviceId: 'phone-$requestId',
    name: name,
    platform: 'android',
    address: '192.168.1.20',
    code: '048392',
    expiresMs:
        expiresMs ??
        DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
  );

  Finder allow() => find.byKey(const ValueKey('link-pair-request-allow'));
  Finder deny() => find.byKey(const ValueKey('link-pair-request-deny'));

  testWidgets('Allow pairs the phone that asked', (tester) async {
    await pumpApp(tester);
    expect(backend.startFeatures, contains('pair.compare'));
    expect(backend.startFeatures, isNot(contains('pair.request')));

    backend.pairRequest(asked());
    await settle(tester);
    expect(find.text('Allow Pixel?'), findsOneWidget);
    // The address tells requests apart; the code belongs to this request.
    expect(
      find.text(
        'It is at 192.168.1.20 and wants to pair with this computer. Allow it '
        'only if it shows the same shapes.',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('0 4 8 3 9 2'), findsOneWidget);

    await tester.tap(allow());
    // The shapes come together before the question closes.
    await settle(tester);
    await settle(tester);
    await settle(tester);
    await settle(tester);
    expect(backend.pairAnswers, [(requestId: 'r1', allow: true)]);
    expect(find.text('Allow Pixel?'), findsNothing);
    expect(find.text('Paired with Pixel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a request with a paired phone\'s ID says allowing replaces it', (
    tester,
  ) async {
    backend.deviceList = [
      const LinkPairedDevice(
        deviceId: 'phone-r1',
        name: 'My Pixel',
        platform: 'android',
      ),
    ];
    await pumpApp(tester);
    backend.pairRequest(asked());
    await settle(tester);
    expect(
      find.textContaining(
        'My Pixel is already paired with this ID. Allowing replaces its '
        'pairing',
      ),
      findsOneWidget,
    );

    await tester.tap(deny());
    await settle(tester);
    backend.pairRequest(asked(requestId: 'r2', name: 'iPad'));
    await settle(tester);
    expect(find.textContaining('already paired'), findsNothing);
  });

  testWidgets('Deny refuses it', (tester) async {
    await pumpApp(tester);
    backend.pairRequest(asked());
    await settle(tester);

    await tester.tap(deny());
    await settle(tester);
    expect(backend.pairAnswers, [(requestId: 'r1', allow: false)]);
    expect(find.text('Allow Pixel?'), findsNothing);
    expect(find.text('Paired with Pixel'), findsNothing);
  });

  testWidgets('a request that ends closes its dialog unanswered', (
    tester,
  ) async {
    await pumpApp(tester);
    backend.pairRequest(asked());
    await settle(tester);
    // Another request waits for the first.
    backend.pairRequest(asked(requestId: 'r2', name: 'iPad'));
    await settle(tester);
    expect(find.text('Allow Pixel?'), findsOneWidget);
    expect(find.text('Allow iPad?'), findsNothing);

    backend.pairRequest(const LinkPairRequestEnded('r1'));
    await settle(tester);
    expect(find.text('Allow Pixel?'), findsNothing);
    expect(find.text('Allow iPad?'), findsOneWidget);
    expect(backend.pairAnswers, isEmpty);

    // One that expired while waiting is never shown.
    backend.pairRequest(asked(requestId: 'r3', name: 'Tab'));
    backend.pairRequest(const LinkPairRequestEnded('r3'));
    await tester.tap(deny());
    await settle(tester);
    expect(find.text('Allow Tab?'), findsNothing);
    expect(backend.pairAnswers, [(requestId: 'r2', allow: false)]);
  });

  testWidgets('the dialog closes when the request expires', (tester) async {
    await pumpApp(tester);
    backend.pairRequest(
      asked(
        expiresMs: DateTime.now()
            .add(const Duration(seconds: 1))
            .millisecondsSinceEpoch,
      ),
    );
    await settle(tester);
    expect(find.text('Allow Pixel?'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.text('Allow Pixel?'), findsNothing);
    expect(backend.pairAnswers, isEmpty);
  });

  testWidgets('a late answer says the request is gone', (tester) async {
    await pumpApp(tester);
    backend.pairAnswered = false;
    backend.pairRequest(asked());
    await settle(tester);

    await tester.tap(allow());
    await settle(tester);
    await settle(tester);
    expect(find.text('The request is no longer waiting.'), findsOneWidget);
    expect(find.text('Paired with Pixel'), findsNothing);
  });
}
