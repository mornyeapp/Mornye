import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/extension_auth_launcher.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';

class _NamedExtensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    extensions: [
      Extension(
        id: 'provider-a',
        name: 'provider-a',
        displayName: 'Provider A',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
      ),
    ],
  );
}

void main() {
  const channel = MethodChannel('com.zarz.mornye/backend');
  const browser = MethodChannel('plugins.flutter.io/url_launcher');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(browser, null);
  });

  Future<void> showApp(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      navigatorKey: AppNavigationService.rootNavigatorKey,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: Text('Library')),
    ),
  );

  testWidgets('missing pending challenge explains why no page opened', (
    tester,
  ) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'getExtensionPendingAuth');
          return null;
        });
    await showApp(tester);
    expect(await openPendingExtensionVerification('provider-a'), isFalse);
    await tester.pump();
    expect(
      find.text(
        'No verification page is available for provider-a. '
        'Retry the download to request a new challenge.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cancelled pending lookup does not show a failure message', (
    tester,
  ) async {
    final pending = Completer<Object?>();
    final cancellation = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) => pending.future);
    await showApp(tester);
    final result = openPendingExtensionVerification(
      'provider-a',
      cancellationSignal: cancellation.future,
    );
    cancellation.complete();
    expect(await result, isFalse);
    pending.complete();
    await tester.pump();
    expect(find.byType(SnackBar), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('two different providers open one host-owned verification page', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var launches = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'completeExtensionSessionGrant') return true;
      expect(call.method, 'getExtensionPendingAuth');
      return {
        'auth_url': 'https://example.invalid/verify?state=sample',
        'verification_owner': 'provider-a',
      };
    });
    messenger.setMockMethodCallHandler(browser, (_) async {
      launches++;
      unawaited(
        PlatformBridge.completeExtensionSessionGrant('provider-a', 'grant'),
      );
      return true;
    });
    await showApp(tester);
    final results = await tester.runAsync(
      () => Future.wait([
        for (final id in ['provider-a', 'provider-b'])
          openVerificationAndAwaitGrant(id, browserMode: 'external'),
      ]).timeout(const Duration(seconds: 3)),
    );
    expect(launches, 1);
    expect(results, [true, true]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final blockedStep in [
    'pending lookup',
    'browser launch',
    'manual help',
    'grant wait',
  ]) {
    testWidgets('verification timeout also bounds $blockedStep', (
      tester,
    ) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final blocked = Completer<Object?>();
      var launches = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'completeExtensionSessionGrant') return true;
        expect(call.method, 'getExtensionPendingAuth');
        if (blockedStep == 'pending lookup') return await blocked.future;
        return {'auth_url': 'https://example.invalid/verify?state=sample'};
      });
      messenger.setMockMethodCallHandler(browser, (_) async {
        launches++;
        if (blockedStep == 'browser launch') return await blocked.future;
        return blockedStep == 'grant wait';
      });
      await showApp(tester);
      bool? granted;
      final waiting = openVerificationAndAwaitGrant(
        'provider-a',
        browserMode: 'in_app_first',
      ).then((value) => granted = value);
      await tester.pumpAndSettle();
      expect(granted, isNull);
      expect(
        launches,
        blockedStep == 'pending lookup'
            ? 0
            : blockedStep == 'manual help'
            ? 2
            : 1,
      );
      if (blockedStep == 'manual help') {
        expect(find.byType(AppAlertDialog), findsOneWidget);
      }
      await tester.pump(extensionVerificationGrantTimeout);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(granted, isFalse, reason: 'Every browser step has a deadline');
      await waiting;
      expect(find.byType(AppAlertDialog), findsNothing);

      // A late native/browser response must not reopen the expired flow.
      blocked.complete(
        blockedStep == 'pending lookup'
            ? {'auth_url': 'https://example.invalid/late'}
            : false,
      );
      await tester.pumpAndSettle();
      expect(
        launches,
        blockedStep == 'pending lookup'
            ? 0
            : blockedStep == 'manual help'
            ? 2
            : 1,
        reason: 'Late failure must not launch the fallback browser',
      );
      expect(find.byType(AppAlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);

      // A fresh attempt can still receive a grant after the timed-out flow.
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'completeExtensionSessionGrant') return true;
        return {'auth_url': 'https://example.invalid/verify?state=retry'};
      });
      messenger.setMockMethodCallHandler(browser, (_) async {
        unawaited(
          PlatformBridge.completeExtensionSessionGrant('provider-a', 'grant'),
        );
        return true;
      });
      expect(
        await tester.runAsync(
          () => openVerificationAndAwaitGrant(
            'provider-a',
            browserMode: 'in_app_first',
          ),
        ),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('the help dialog and the missing page message name the '
      'extension that asked', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [extensionProvider.overrideWith(_NamedExtensions.new)],
        child: MaterialApp(
          navigatorKey: AppNavigationService.rootNavigatorKey,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: Text('Library')),
        ),
      ),
    );
    expect(extensionVerificationName('provider-a'), 'Provider A');
    // An extension the app does not know keeps its id.
    expect(extensionVerificationName('provider-b'), 'provider-b');

    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(await openPendingExtensionVerification('provider-a'), isFalse);
    await tester.pump();
    expect(
      find.textContaining('No verification page is available for Provider A.'),
      findsOneWidget,
    );

    final cancellation = Completer<void>();
    unawaited(
      showExtensionVerificationHelpDialog(
        'provider-a',
        Uri.parse('https://example.invalid/verify?state=sample'),
        cancellationSignal: cancellation.future,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Requested by Provider A'), findsOneWidget);
    cancellation.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AppAlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pasting without a callback says what to do', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData'
          ? <String, Object?>{'text': 'not a callback'}
          : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [extensionProvider.overrideWith(_NamedExtensions.new)],
        child: MaterialApp(
          navigatorKey: AppNavigationService.rootNavigatorKey,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: Text('Library')),
        ),
      ),
    );
    final cancellation = Completer<void>();
    unawaited(
      showExtensionVerificationHelpDialog(
        'provider-a',
        Uri.parse('https://example.invalid/verify?state=sample'),
        cancellationSignal: cancellation.future,
      ),
    );
    await tester.pumpAndSettle();
    // A page message would sit behind the dialog's barrier.
    Finder inDialog(String text) => find.descendant(
      of: find.byType(AppAlertDialog),
      matching: find.text(text),
    );
    await tester.tap(find.text('Paste callback'));
    await tester.pumpAndSettle();
    expect(
      inDialog(
        'No verification callback found on the clipboard. Copy it from '
        'the browser, then paste again.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Copy link'));
    await tester.pumpAndSettle();
    expect(inDialog('Verification link copied'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    cancellation.complete();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cancelling a wait dismisses its already-visible help dialog', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'auth_url': 'https://example.invalid/verify?state=sample'},
    );
    messenger.setMockMethodCallHandler(browser, (_) async => true);
    await showApp(tester);
    final cancellation = Completer<void>();
    final waiting = openVerificationAndAwaitGrant(
      'provider-a',
      browserMode: 'in_app_first',
      cancellationSignal: cancellation.future,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(find.byType(AppAlertDialog), findsOneWidget);
    cancellation.complete();
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(await waiting, isFalse);
    await tester.pumpAndSettle();
    expect(find.byType(AppAlertDialog), findsNothing);
    expect(find.text('Library'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
