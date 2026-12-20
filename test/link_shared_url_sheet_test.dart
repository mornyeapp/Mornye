import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/link/link_actions.dart';

import 'support/link_fakes.dart';

const _url = 'https://music.example.com/album/1';

void main() {
  final download = find.text('Download on Studio PC');
  final open = find.text('Open on Studio PC');
  final spinner = find.descendant(
    of: find.widgetWithText(AppSheetOption, 'Download on Studio PC'),
    matching: find.byType(AppLoadingIndicator),
  );

  /// Opens the shared link sheet from a page above the home route, so a
  /// stray pop would show.
  Future<FakeLinkClient> pumpSheet(
    WidgetTester tester, {
    bool mornye = false,
    Completer<Object?>? reply,
  }) async {
    final client = FakeLinkClient(
      onPost: (_, _) => reply?.future ?? {'queued': 1},
    );
    addTearDown(client.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [linkPhoneClientProvider.overrideWithValue(client)],
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: Text('Home')),
        ),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showLinkSharedUrlSheet(context, ref, _url),
                child: const Text('Share'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    return client;
  }

  Future<void> frames(WidgetTester tester, [int count = 30]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';
    testWidgets('$style: a shared link downloads on the computer', (
      tester,
    ) async {
      final client = await pumpSheet(tester, mornye: mornye);
      expect(open, findsOneWidget);
      await tester.tap(download);
      await tester.pumpAndSettle();
      expect(client.posts.single.op, LinkOps.downloads);
      expect(client.posts.single.body['url'], _url);
      expect(download, findsNothing);
      expect(find.text('Share'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Mornye: the sheet closes before the computer answers', (
    tester,
  ) async {
    final reply = Completer<Object?>();
    await pumpSheet(tester, mornye: true, reply: reply);
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(download, findsNothing);
    reply.complete({'queued': 1});
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Material: the chosen option spins until the computer answers', (
    tester,
  ) async {
    final reply = Completer<Object?>();
    final client = await pumpSheet(tester, reply: reply);
    expect(spinner, findsNothing);
    await tester.tap(download);
    await frames(tester);
    expect(download, findsOneWidget);
    expect(spinner, findsOneWidget);
    // One request at a time.
    await tester.tap(open, warnIfMissed: false);
    await frames(tester, 2);
    expect(client.posts, hasLength(1));
    reply.complete({'queued': 1});
    await tester.pumpAndSettle();
    expect(download, findsNothing);
    expect(find.text('Share'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Material: a sheet swiped away while waiting stays closed', (
    tester,
  ) async {
    final reply = Completer<Object?>();
    await pumpSheet(tester, reply: reply);
    await tester.tap(download);
    await frames(tester, 4);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(download, findsNothing);
    reply.complete({'queued': 1});
    await tester.pumpAndSettle();
    // The answer closes nothing else.
    expect(find.text('Share'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
