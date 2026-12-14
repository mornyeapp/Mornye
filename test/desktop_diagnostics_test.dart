import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/app_crash_report.dart';
import 'package:mornye/services/desktop_diagnostics.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('desktop-diagnostics-');
  });

  tearDown(() => directory.delete(recursive: true));

  Directory osReports() =>
      Directory(p.join(directory.path, 'os-reports'))
        ..createSync(recursive: true);

  DesktopDiagnostics session(int processId, {int maxLogBytes = 1 << 20}) {
    final diagnostics = DesktopDiagnostics(
      directory: directory,
      processId: processId,
      maxLogBytes: maxLogBytes,
      osCrashReportDirectory: osReports(),
    )..beginSession(device: 'test-os 1');
    addTearDown(diagnostics.close);
    return diagnostics;
  }

  LogEntry entry(String message) => LogEntry(
    timestamp: DateTime.utc(2026, 10, 20),
    level: 'ERROR',
    tag: 'Test',
    message: message,
  );

  test('a clean quit leaves nothing to report', () async {
    final first = session(1);
    expect(first.sessionMarkerExists, true);
    first.endSession();
    expect(first.sessionMarkerExists, false);
    await first.close();

    final second = session(2);
    expect(second.pendingCrash(), isNull);
    expect(second.latestCrash(), isNull);
  });

  test('a force quit without crash evidence is logged, not reported', () async {
    final first = session(1);
    first.writeEntry(entry('before the force quit'));
    await first.close();

    final second = session(2);
    expect(second.pendingCrash(), isNull);
    expect(second.latestCrash(), isNull);
    await second.close();
    expect(
      second.logFile.readAsStringSync(),
      contains('ended without quitting'),
    );
  });

  test('an OS crash report from that session becomes a report', () async {
    final first = session(1);
    await first.close();
    final executable = p.basenameWithoutExtension(Platform.resolvedExecutable);
    File(
      p.join(osReports().path, '$executable-2026-10-20-170000.ips'),
    ).writeAsStringSync('{"exception": "EXC_BAD_ACCESS"}');

    final report = session(2).pendingCrash()!;
    expect(report['reason'], 'App crash');
    expect(report['trace'], contains('EXC_BAD_ACCESS'));
  });

  test('an unclean exit after a runtime error becomes a report', () async {
    final first = session(1);
    first.writeEntry(entry('before the crash'));
    first.recordRuntimeError(error: 'StateError', stack: '#0 main', logs: '');
    await first.close();

    final second = session(2);
    final report = second.pendingCrash()!;
    expect(report['reason'], 'App error');
    expect(report['description'], 'StateError');
    expect(report['recent_logs'], contains('before the crash'));
    expect(report['runtime_error'], 'StateError');
    expect(report['device'], 'test-os 1');
    final parsed = AppCrashReport.fromMap(report);
    expect(parsed.isAnr, false);
    expect(parsed.report, contains('before the crash'));

    second.markShown(report['id'] as String);
    expect(second.pendingCrash(), isNull);
    expect(second.latestCrash(), isNotNull);
    second.dismiss(report['id'] as String);
    expect(second.latestCrash(), isNull);
  });

  test('an older unshown report remains available only in history', () async {
    final first = session(1);
    first.recordRuntimeError(error: 'Old error', stack: '#0 main', logs: '');
    await first.close();
    final second = session(2);
    expect(second.pendingCrash(), isNotNull);
    second.endSession();
    await second.close();
    final third = session(3);
    expect(third.pendingCrash(), isNull);
    expect(third.latestCrash()?['description'], 'Old error');
  });

  test('a handled Flutter error alone cannot explain a force quit', () async {
    final first = session(1);
    first.recordRuntimeError(
      error: 'Disposed widget',
      stack: '#0 State.setState',
      logs: '',
      handled: true,
    );
    await first.close();
    expect(session(2).pendingCrash(), isNull);
  });

  test('a handled error preserves a preceding fatal error', () async {
    final first = session(1);
    first.recordRuntimeError(error: 'Fatal', stack: '#0 main', logs: '');
    first.recordRuntimeError(
      error: 'Widget failed',
      stack: '#0 build',
      logs: '',
      handled: true,
    );
    await first.close();
    final report = session(2).pendingCrash()!;
    expect(report['description'], 'Fatal');
    expect(report['recent_logs'], contains('Widget failed'));
  });

  test('slow frames log only the longest delay, ignoring idle gaps', () {
    FrameTiming frame(int start, int buildMs) => FrameTiming(
      vsyncStart: start,
      buildStart: start + 1000,
      buildFinish: start + (buildMs + 1) * 1000,
      rasterStart: start + (buildMs + 1) * 1000,
      rasterFinish: start + (buildMs + 3) * 1000,
      rasterFinishWallTime: start + (buildMs + 3) * 1000,
    );
    final idle = [frame(0, 5), frame(10000000, 6)];
    expect(DesktopDiagnostics.slowFrameSummary(idle), isNull);
    expect(
      DesktopDiagnostics.slowFrameSummary([
        ...idle,
        frame(11000000, 1500),
        frame(13000000, 1100),
      ]),
      'Slow frame 1503 ms (vsync delay 1 ms, build 1500 ms, raster 2 ms)',
    );
  });

  test('a runtime error long before a force quit is not the report', () async {
    final errorAt = DateTime(2026, 11, 13, 13, 49);
    final first = DesktopDiagnostics(
      directory: directory,
      processId: 1,
      now: () => errorAt,
      osCrashReportDirectory: osReports(),
    )..beginSession(device: 'test-os 1');
    first.recordRuntimeError(error: 'StateError', stack: '#0 main', logs: '');
    first.writeEntry(entry('still working'));
    await first.close();
    // The session kept logging for longer, then was force quit.
    first.logFile.setLastModifiedSync(
      errorAt.add(
        DesktopDiagnostics.runtimeErrorExitWindow + const Duration(seconds: 1),
      ),
    );

    final second = session(2);
    expect(second.pendingCrash(), isNull);
    expect(second.latestCrash(), isNull);
    await second.close();
    expect(
      second.logFile.readAsStringSync(),
      contains('ended without quitting'),
    );
  });

  test('a runtime error right before the exit is the report', () async {
    final errorAt = DateTime(2026, 11, 13, 13, 49);
    final first = DesktopDiagnostics(
      directory: directory,
      processId: 1,
      now: () => errorAt,
      osCrashReportDirectory: osReports(),
    )..beginSession(device: 'test-os 1');
    first.recordRuntimeError(error: 'StateError', stack: '#0 main', logs: '');
    await first.close();
    first.logFile.setLastModifiedSync(errorAt.add(const Duration(seconds: 2)));

    expect(session(2).pendingCrash()!['reason'], 'App error');
  });

  test('a Rust panic from that session is the report trace', () async {
    final first = session(1);
    await first.close();
    File(
      p.join(directory.path, DesktopDiagnostics.panicLogFileName),
    ).writeAsStringSync(
      "[2026-10-20T00:00:00Z] thread 'worker' panicked at src/a.rs:1: "
      'boom\nbacktrace\n',
    );

    final report = session(2).pendingCrash()!;
    expect(report['reason'], 'Rust panic');
    expect(report['description'], contains('panicked at src/a.rs:1: boom'));
    expect(report['trace'], contains('backtrace'));
  });

  test('a hot restart in the same process is not a crash', () async {
    final first = session(7);
    await first.close();
    expect(session(7).pendingCrash(), isNull);
  });

  test('log files rotate by size', () async {
    final diagnostics = session(1, maxLogBytes: 200);
    for (var i = 0; i < 12; i++) {
      diagnostics.writeEntry(entry('line $i ${'x' * 40}'));
    }
    await diagnostics.close();
    final names =
        directory
            .listSync()
            .map((file) => p.basename(file.path))
            .where((name) => name.startsWith('mornye'))
            .toList()
          ..sort();
    expect(names, ['mornye.1.log', 'mornye.2.log', 'mornye.log']);
    expect(diagnostics.logFile.readAsStringSync(), contains('line 11'));
    expect(diagnostics.logFile.lengthSync(), lessThanOrEqualTo(200));
  });
}
