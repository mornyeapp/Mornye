import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/app_crash_report.dart';
import 'package:mornye/providers/app_crash_provider.dart';
import 'package:mornye/services/app_crash_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_crash_banner.dart';
import 'package:mornye/widgets/error_card.dart' show StateBadge;

import 'support/tooltip_finder.dart';

class _ReportSaver extends FilePickerPlatform {
  final requests = <({String name, String mime, String text})>[];
  bool fail = false;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    @Deprecated('Unused here') List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    requests.add((name: fileName, mime: mimeType, text: utf8.decode(bytes)));
    if (fail) throw PlatformException(code: 'disk_full');
    return null; // The user cancelled the system dialog.
  }
}

_ReportSaver _captureSaves() {
  final previous = FilePickerPlatform.instance;
  final saver = _ReportSaver();
  FilePickerPlatform.instance = saver;
  addTearDown(() => FilePickerPlatform.instance = previous);
  return saver;
}

Future<void> _pumpNotice(
  WidgetTester tester, {
  bool mornye = false,
  Locale locale = const Locale('en'),
  AppCrashReport? report,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (report != null)
          appCrashProvider.overrideWithBuild((ref, notifier) => report),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: SingleChildScrollView(child: AppCrashBanner()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> _report() => {
  'id': '123456',
  'timestamp': 123456,
  'reason': 'Native crash',
  'description': 'Fatal signal 6 (SIGABRT)',
  'version': '5.2.0 (2162)',
  'device': 'Example Phone',
  'android': '15',
  'sdk': 35,
  'trace': 'Abort message: invalid pointer\n#0 pc 1234 libdecoder.so',
  'runtime_error': 'StateError: request failed access_token=secret-value',
  'runtime_stack': '#0 Example.decode (example.dart:12)',
};

void main() {
  test('an error line ends with the first frames of its stack', () {
    final stack = StackTrace.fromString(
      '#0      Player.load (package:example/player.dart:12)\n'
      '#1      Queue.next (package:example/queue.dart:40)\n'
      '#2      Shell.tap (package:example/shell.dart:7)\n',
    );
    expect(
      firstStackFrames(stack, count: 2),
      ' at Player.load (package:example/player.dart:12) < '
      'Queue.next (package:example/queue.dart:40)',
    );
    expect(firstStackFrames(null), '');
    expect(firstStackFrames(StackTrace.empty), '');
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Map<String, dynamic>? stored;
  Map<Object?, Object?>? runtimeError;
  String? clipboard;
  var failDismiss = false;
  String? dismissedId;
  String? shownId;
  var shownCalls = 0;

  setUp(() {
    stored = _report();
    runtimeError = null;
    clipboard = null;
    failDismiss = false;
    dismissedId = null;
    shownId = null;
    shownCalls = 0;
    messenger.setMockMethodCallHandler(backend, (call) async {
      switch (call.method) {
        case 'getPendingAppCrash':
          if (stored?['id'] == shownId || stored?['id'] == dismissedId) {
            return null;
          }
          return stored;
        case 'getLatestAppCrash':
          return stored;
        case 'markAppCrashShown':
          shownCalls++;
          if ((call.arguments as Map)['id'] == stored?['id']) {
            shownId = stored?['id'] as String?;
          }
          return null;
        case 'dismissAppCrash':
          if (failDismiss) throw PlatformException(code: 'disk_full');
          if ((call.arguments as Map)['id'] == stored?['id']) {
            dismissedId = stored?['id'] as String?;
          }
          return null;
        case 'recordAppRuntimeError':
          runtimeError = call.arguments as Map<Object?, Object?>;
          return null;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(backend, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    LogBuffer().clear();
  });

  test(
    'report contains original error, native and Dart stacks, and device info',
    () {
      final report = AppCrashReport.fromMap(_report());
      expect(report.report, contains('Example Phone'));
      expect(report.report, contains('5.2.0 (2162)'));
      expect(report.report, contains('Fatal signal 6 (SIGABRT)'));
      expect(report.report, contains('#0 pc 1234 libdecoder.so'));
      expect(report.report, contains('example.dart:12'));
      expect(report.report, contains('[REDACTED]'));
      expect(report.report, isNot(contains('secret-value')));
    },
  );

  test('missing OS trace is explicit and does not fabricate a cause', () {
    final report = AppCrashReport.fromMap(_report()..remove('trace'));
    expect(report.report, contains('Android did not provide a stack trace'));
    expect(report.report, contains('Fatal signal 6 (SIGABRT)'));
  });

  test('crash reports preserve process importance and session duration', () {
    final values = _report()
      ..remove('trace')
      ..addAll({
        'reason_code': 5,
        'process_name': 'example.app',
        'process_id': 123,
        'importance_code': 100,
        'importance_label': 'Foreground activity',
        'session_duration_ms': 65000,
        'pss_kb': 0,
        'rss_kb': 245104,
      });
    final report = AppCrashReport.fromMap(values).report;
    expect(report, contains('Process state before exit: Foreground activity'));
    expect(
      report,
      contains('Process importance before exit (Android code): 100'),
    );
    expect(report, contains('Session duration before exit (ms): 65000'));
    expect(report, contains('Last sampled PSS (KB): 0'));
    expect(report, contains('Last sampled RSS (KB): 245104'));
    expect(report, contains('Android did not provide a stack trace'));
  });

  test(
    'reading alone does not consume a notice and dismissal preserves diagnostics',
    () async {
      var container = ProviderContainer();
      expect((await container.read(appCrashProvider.future))?.id, '123456');
      container.dispose();
      container = ProviderContainer();
      addTearDown(container.dispose);
      expect((await container.read(appCrashProvider.future))?.id, '123456');
      await container.read(appCrashProvider.notifier).dismiss('123456');
      expect(container.read(appCrashProvider).value, isNull);
      expect(stored, isNotNull);
      expect(
        (await container.read(latestAppCrashProvider.future))?.id,
        '123456',
      );
    },
  );

  test('ANR classification uses the native reason code', () {
    expect(AppCrashReport.fromMap(_report()).isAnr, isFalse);
    expect(
      AppCrashReport.fromMap(_report()..['reason_code'] = 6).isAnr,
      isTrue,
    );
  });

  testWidgets(
    'rendered notice stays usable but does not return on next launch',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: SingleChildScrollView(child: AppCrashBanner()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(shownId, '123456');
      expect(shownCalls, 1);
      expect(find.text('The app previously crashed'), findsOneWidget);
      await tester.tap(find.text('Copy report for developer'));
      await tester.pumpAndSettle();
      expect(clipboard, contains('invalid pointer'));
      expect(shownCalls, 1);
      final nextLaunch = ProviderContainer();
      expect(await nextLaunch.read(appCrashProvider.future), isNull);
      expect(
        (await nextLaunch.read(latestAppCrashProvider.future))?.id,
        '123456',
      );
      nextLaunch.dispose();
    },
  );

  testWidgets('diagnostics can open a seen ANR without another notification', (
    tester,
  ) async {
    final saver = _captureSaves();
    shownId = '123456';
    stored!['reason_code'] = 6;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('id'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SingleChildScrollView(
              child: AppCrashBanner(diagnostic: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aplikasi sebelumnya berhenti merespons'), findsOneWidget);
    expect(find.text('Aplikasi sebelumnya mengalami crash'), findsNothing);
    expect(find.text('Tutup'), findsNothing);
    expect(shownCalls, 0);
    await tester.tap(find.text('Salin laporan untuk developer'));
    await tester.pumpAndSettle();
    expect(clipboard, contains('Android exit reason code: 6'));
    expect(find.text('Bagikan sebagai .txt'), findsOneWidget);
    await tester.tap(find.text('Lihat error dan log'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan sebagai .txt'));
    await tester.pumpAndSettle();
    expect(saver.requests.single.name, 'Mornye-anr-123456.txt');
    expect(saver.requests.single.mime, 'text/plain');
    expect(saver.requests.single.text, clipboard);
    expect(find.text('Laporan gagal diekspor. Coba lagi.'), findsNothing);
    expect(shownCalls, 0);
    expect(dismissedId, isNull);
  });

  testWidgets('phone shares the whole redacted report as one UTF-8 file', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    stored!['trace'] =
        'Thread 7: mali-event-hand\n'
        '${'#1 pc 12345 /vendor/lib64/egl/libGLES_mali.so\n' * 2400}'
        '最後の行 🎵';
    final expected = AppCrashReport.fromMap(stored!).report;
    final temp = Directory.systemTemp.createTempSync('mornye-report-');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    late final Completer<Map<Object?, Object?>> sent;
    late String contents;
    var calls = 0;
    messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
    messenger.setMockMethodCallHandler(share, (call) async {
      calls++;
      final args = call.arguments as Map<Object?, Object?>;
      final path = (args['paths'] as List<Object?>).single as String;
      contents = File(path).readAsStringSync();
      sent.complete(args);
      return '';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(share, null);
      temp.deleteSync(recursive: true);
    });
    await _pumpNotice(tester);
    expect(calls, 0);
    final args = await tester.runAsync(() async {
      sent = Completer<Map<Object?, Object?>>();
      await tester.tap(find.text('Share as .txt'));
      await tester.tap(find.text('Share as .txt'));
      final args = await sent.future.timeout(const Duration(seconds: 5));
      // The platform callback precedes the asynchronous file cleanup.
      for (var i = 0; i < 100 && temp.listSync().isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return args;
    });
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(args!['text'], isNull);
    expect(args['mimeTypes'], ['text/plain']);
    expect(args['originWidth'], greaterThan(0));
    final file = File((args['paths'] as List<Object?>).single as String);
    expect(file.uri.pathSegments.last, 'Mornye-crash-123456.txt');
    expect(temp.listSync(), isEmpty);
    expect(contents, expected);
    expect(contents, contains('最後の行 🎵'));
    expect(contents, isNot(contains('secret-value')));
    expect(contents, contains('[REDACTED]'));
    expect(clipboard, isNull);
    expect(dismissedId, isNull);
    expect(find.text('Share as .txt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop saves a report and allows retry after a failed export', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final saver = _captureSaves()..fail = true;
    await _pumpNotice(
      tester,
      mornye: true,
      report: AppCrashReport.fromMap(stored!),
    );
    expect(find.text('Share as .txt'), findsNothing);
    await tester.tap(find.text('Save as .txt'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not export the report. Please try again.'),
      findsOneWidget,
    );
    saver.fail = false;
    await tester.tap(find.text('Save as .txt'));
    await tester.pumpAndSettle();
    expect(saver.requests, hasLength(2));
    expect(saver.requests.last.name, 'Mornye-crash-123456.txt');
    expect(saver.requests.last.mime, 'text/plain');
    expect(saver.requests.last.text, AppCrashReport.fromMap(stored!).report);
    expect(clipboard, isNull);
    expect(dismissedId, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an inactive tab does not consume its crash notice', (
    tester,
  ) async {
    final active = ValueNotifier(false);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: active,
              builder: (context, enabled, child) =>
                  TickerMode(enabled: enabled, child: child!),
              child: const SingleChildScrollView(child: AppCrashBanner()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(shownCalls, 0);
    active.value = true;
    await tester.pumpAndSettle();
    expect(shownCalls, 1);
  });

  test('failed dismissal retains the report for another attempt', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(appCrashProvider.future);
    failDismiss = true;
    await expectLater(
      container.read(appCrashProvider.notifier).dismiss('123456'),
      throwsA(isA<PlatformException>()),
    );
    expect(container.read(appCrashProvider).value?.id, '123456');
  });

  test(
    'global Dart error capture preserves stacks and redacted recent logs',
    () async {
      LogBuffer().add(
        LogEntry(
          timestamp: DateTime(2026),
          level: 'ERROR',
          tag: 'Player',
          message: 'decoder failed',
        ),
      );
      await AppCrashService.recordRuntimeError(
        StateError('api_key=hidden-key'),
        StackTrace.fromString('player.dart:42'),
      );
      expect(runtimeError?['error'], contains('[REDACTED]'));
      expect(runtimeError?['error'], isNot(contains('hidden-key')));
      expect(runtimeError?['stack'], contains('player.dart:42'));
      expect(runtimeError?['logs'], contains('decoder failed'));
      // Context capture alone does not create a confirmed crash report.
      stored = null;
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(await container.read(appCrashProvider.future), isNull);
    },
  );

  for (final mornye in [false, true]) {
    testWidgets(
      'report actions wrap on a narrow phone with large text ($mornye)',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _pumpNotice(tester, mornye: mornye, locale: const Locale('id'));
        final share = find.text('Bagikan sebagai .txt');
        await tester.ensureVisible(share);
        expect(share.hitTestable(), findsOneWidget);
        final details = find.text('Lihat error dan log');
        await tester.ensureVisible(details);
        await tester.tap(details);
        await tester.pumpAndSettle();
        expect(find.text('Simpan sebagai .txt').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Home crash card copies full report and dismisses ($mornye)', (
      tester,
    ) async {
      await _pumpNotice(tester, mornye: mornye, locale: const Locale('id'));
      expect(find.text('Aplikasi sebelumnya mengalami crash'), findsOneWidget);
      expect(find.text('Fatal signal 6 (SIGABRT)'), findsOneWidget);
      expect(find.text('Bagikan sebagai .txt'), findsOneWidget);
      await tester.tap(find.text('Salin laporan untuk developer'));
      await tester.pumpAndSettle();
      expect(clipboard, contains('Abort message: invalid pointer'));
      expect(clipboard, contains('Example Phone'));
      expect(clipboard, isNot(contains('secret-value')));
      expect(find.text('Aplikasi sebelumnya mengalami crash'), findsOneWidget);
      // The full report opens in a sheet rather than expanding on Home.
      expect(find.textContaining('Abort message'), findsNothing);
      await tester.tap(find.text('Lihat error dan log'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Abort message: invalid pointer'), findsOne);
      Navigator.of(tester.element(find.byType(AppCrashBanner))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tutup'));
      await tester.pumpAndSettle();
      expect(find.text('Aplikasi sebelumnya mengalami crash'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Material phone shows the crash as a calm boxed row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SingleChildScrollView(child: AppCrashBanner()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The app previously crashed'), findsOneWidget);
    expect(find.byType(StateBadge), findsOneWidget);
    expect(find.byType(AppContentCard), findsNothing);
    // The raw reason waits in the full report.
    expect(find.text('Fatal signal 6 (SIGABRT)'), findsNothing);
    await tester.tap(find.text('Copy report for developer'));
    await tester.pumpAndSettle();
    expect(clipboard, contains('Abort message: invalid pointer'));
    await tester.tap(findByTooltip('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.text('The app previously crashed'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no crash means no Home card', (tester) async {
    stored = null;
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: AppCrashBanner())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppCrashBanner), findsOneWidget);
    expect(find.text('The app previously crashed'), findsNothing);
    expect(find.byType(AppContentCard), findsNothing);
  });
}
