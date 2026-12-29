import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/services/update_download.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/update_dialog.dart';
import 'package:mornye/widgets/update_sheet.dart';

import 'support/reduced_motion.dart';

/// A download that sends no bytes until its client is closed, which ends
/// the transfer with an error as closing a real client does.
class _HeldClient extends http.BaseClient {
  final _body = StreamController<List<int>>();
  int requests = 0;
  bool closed = false;

  void give(int bytes) => _body.add(List.filled(bytes, 0));

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests++;
    return http.StreamedResponse(_body.stream, 200, contentLength: 1 << 20);
  }

  @override
  void close() {
    if (closed) return;
    closed = true;
    _body
      ..addError(http.ClientException('Connection closed'))
      ..close();
  }
}

void main() {
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('update-cancel-test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async => temp.path);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    debugDesktopPlatformOverride = null;
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  UpdateInfo info(String changelog) => UpdateInfo(
    version: '9.0.0',
    changelog: changelog,
    downloadUrl: 'https://example.test/releases/9.0.0',
    installKind: UpdateInstallKind.linuxAppImage,
    assetName: 'App-v9.0.0-linux-x86_64.AppImage',
    assetUrl: 'https://example.test/App-v9.0.0-linux-x86_64.AppImage',
    assetSha256: '0' * 64,
    appImagePath: '${temp.path}/App.AppImage',
  );

  /// Lets the download's file work and the frames run until [done].
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(done(), isTrue);
  }

  bool partLeft() => temp
      .listSync(recursive: true)
      .any((entry) => entry.path.endsWith('.part'));

  /// Opens the update prompt on a computer and starts its download.
  Future<_HeldClient> startDownload(
    WidgetTester tester, {
    bool mornye = true,
    bool forced = false,
    String changelog = '- Better playback',
    VoidCallback? beforePress,
  }) async {
    if (!mornye) reduceMotion(tester);
    addTearDown(() => UpdateDownload.instance.debugSet(null, .offer));
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    debugDesktopPlatformOverride = true;
    final client = _HeldClient();
    await http.runWithClient(() async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showUpdateDialog(
                      context,
                      updateInfo: info(changelog),
                      onDisableUpdates: () {},
                      forced: forced,
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      beforePress?.call();
      await tester.tap(find.text(mornye ? 'Download & Install' : 'Download'));
      await tester.pump();
    }, () => client);
    await until(tester, () => client.requests > 0);
    return client;
  }

  for (final way in ['Cancel', 'Escape', 'a click beside it']) {
    testWidgets('$way during a computer download ends the transfer and '
        'installs nothing', (tester) async {
      final client = await startDownload(tester);

      switch (way) {
        case 'Cancel':
          await tester.tap(find.text('Cancel'));
        case 'Escape':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        default:
          await tester.tapAt(const Offset(20, 20));
      }
      await until(tester, () => client.closed && !partLeft());
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Update Available'), findsNothing);
      expect(File('${temp.path}/App.AppImage').existsSync(), isFalse);
      expect(client.requests, 1);
    });
  }

  testWidgets('the prompt shrinks to its progress without a jump', (
    tester,
  ) async {
    double height() =>
        tester.getRect(find.byType(DesktopPushButton).last).bottom -
        tester.getRect(find.text('Update Available')).top;
    final heights = <double>[];
    final client = await startDownload(
      tester,
      changelog: [for (var i = 0; i < 12; i++) '- Better playback'].join('\n'),
      beforePress: () => heights.add(height()),
    );
    heights.add(height());
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      heights.add(height());
    }
    final way = heights.first - heights.last;
    expect(way, greaterThan(20));
    for (var i = 1; i < heights.length; i++) {
      expect(heights[i - 1] - heights[i], lessThan(way * .6));
    }
    client.close();
    await until(tester, () => !partLeft());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a required download goes on through Escape', (tester) async {
    final client = await startDownload(tester, forced: true);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 1));
    expect(client.closed, isFalse);
    expect(find.text('Update required'), findsOneWidget);

    // Ends the held transfer so no timer outlives the test.
    client.close();
    await until(tester, () => !partLeft());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a Material download goes on without its sheet', (tester) async {
    final client = await startDownload(tester, mornye: false);
    expect(find.text('Downloading 9.0.0'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsNothing);
    expect(client.closed, isFalse);

    // Asked for again, the sheet shows how far it is.
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Downloading 9.0.0'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await until(tester, () => client.closed && !partLeft());
    await tester.pumpAndSettle();
    expect(find.text('Download'), findsOneWidget);
    expect(client.requests, 1);
  });

  testWidgets('a connection that falls silent promises no time', (
    tester,
  ) async {
    final client = await startDownload(tester, mornye: false);
    for (var i = 0; i < 6; i++) {
      client.give(1 << 16);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 450)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.textContaining(' left'), findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
    expect(find.textContaining(' left'), findsNothing);
    expect(find.text('Downloading 9.0.0'), findsOneWidget);

    client.close();
    await until(tester, () => !partLeft());
    await tester.pumpAndSettle();
  });
}
