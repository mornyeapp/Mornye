import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/update_dialog.dart';

/// A download that sends no bytes until its client is closed, which ends
/// the transfer with an error as closing a real client does.
class _HeldClient extends http.BaseClient {
  final _body = StreamController<List<int>>();
  int requests = 0;
  bool closed = false;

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

  UpdateInfo info() => UpdateInfo(
    version: '9.0.0',
    changelog: '- Better playback',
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
    bool forced = false,
  }) async {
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
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showUpdateDialog(
                      context,
                      updateInfo: info(),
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
      await tester.tap(find.text('Download & Install'));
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
}
