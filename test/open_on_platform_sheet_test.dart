import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/error_card.dart' show EmptyState;
import 'package:mornye/widgets/open_on_platform_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'theme rebuild retains completed lookup; identifiers replace it',
    (tester) async {
      const channel = MethodChannel('com.zarz.mornye/backend');
      final calls = <MethodCall>[];
      final pending = Completer<Map<String, dynamic>>();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        if (calls.length == 1) {
          return {
            'platforms': {'spotify': 'https://example.test/one'},
          };
        }
        return pending.future;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      Widget app(Brightness brightness, String id) => MaterialApp(
        theme: ThemeData(brightness: brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: OpenOnPlatformSheet(spotifyId: id)),
      );
      await tester.pumpWidget(app(Brightness.light, 'one'));
      await tester.pumpAndSettle();
      expect(find.text('Spotify'), findsOneWidget);
      await tester.pumpWidget(app(Brightness.dark, 'one'));
      await tester.pumpAndSettle();
      expect(calls.length, 1);
      expect(find.text('Spotify'), findsOneWidget);
      expect(find.byType(AppLoadingIndicator), findsNothing);
      await tester.pumpWidget(app(Brightness.dark, 'two'));
      await tester.pump();
      expect(calls.length, 2);
      expect(calls.last.arguments, {'spotify_id': 'two', 'isrc': ''});
      expect(find.byType(AppLoadingIndicator), findsOneWidget);
      pending.complete({
        'platforms': {'appleMusic': 'https://example.test/two'},
      });
      await tester.pumpAndSettle();
      expect(find.text('Apple Music'), findsOneWidget);
      expect(find.text('Spotify'), findsNothing);
    },
  );

  testWidgets('a failed lookup says so and retries', (tester) async {
    const channel = MethodChannel('com.zarz.mornye/backend');
    var calls = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls++;
      if (calls == 1) throw PlatformException(code: 'offline');
      return {
        'platforms': {'exampleService': 'https://example.test/one'},
      };
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: OpenOnPlatformSheet(isrc: 'XX0000000001')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No platform links found for this track.'), findsNothing);
    expect(find.textContaining("Couldn't look up the links"), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Example Service'), findsOneWidget);
  });

  testWidgets('a link that does not open says so in the sheet', (tester) async {
    const channel = MethodChannel('com.zarz.mornye/backend');
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {
        'platforms': {'exampleService': 'https://example.test/one'},
      },
    );
    messenger.setMockMethodCallHandler(launcher, (_) async => false);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(launcher, null);
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: OpenOnPlatformSheet(isrc: 'XX0000000001')),
      ),
    );
    await tester.pumpAndSettle();
    const notice = 'Unable to open link. Please try again.';
    expect(find.text(notice), findsNothing);
    await tester.tap(find.text('Example Service'));
    await tester.pumpAndSettle();
    expect(find.text(notice), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a Material phone keeps the sheet colour behind the links', (
    tester,
  ) async {
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {
        'platforms': {'exampleService': 'https://example.test/one'},
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  OpenOnPlatformSheet.show(context, isrc: 'XX0000000001'),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Example Service'), findsOneWidget);
    final sheet = find.byType(BottomSheet);
    // The rows' own colour as the sheet colour would hide them.
    expect(
      tester.widget<BottomSheet>(sheet).backgroundColor,
      Theme.of(tester.element(sheet)).colorScheme.surfaceContainerLow,
    );
  });

  testWidgets('a Material tablet sheet keeps to its loading and failed rows', (
    tester,
  ) async {
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger = tester.binding.defaultBinaryMessenger;
    final answer = Completer<Object?>();
    messenger.setMockMethodCallHandler(channel, (_) => answer.future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view
      ..physicalSize = const Size(800, 1280)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  OpenOnPlatformSheet.show(context, isrc: 'XX0000000001'),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final sheet = find.byType(BottomSheet);
    expect(find.byType(AppLoadingIndicator), findsOneWidget);
    // A short look-up keeps the sheet short rather than half the screen.
    expect(tester.getSize(sheet).height, lessThan(320));

    answer.completeError(PlatformException(code: 'offline'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.byKey(const ValueKey('open-on-retry')), findsOneWidget);
    expect(tester.getSize(sheet).height, lessThan(480));
    // The empty box keeps the groups' inset from the sheet's sides.
    final box = tester.getRect(find.byType(EmptyState));
    expect(box.left - tester.getRect(sheet).left, greaterThanOrEqualTo(16));
  });
}
