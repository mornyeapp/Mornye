import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse, FrameTiming;

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';

/// Desktop crash and log handling (desktop design 6.6), without telemetry:
/// rotating log files in `<app support>/logs`, a "session running" marker
/// that reveals an unclean exit on the next launch, and the crash report the
/// existing crash banner shows (the Android `AppCrashReporter` contract:
/// `getPendingAppCrash`, `getLatestAppCrash`, `markAppCrashShown`,
/// `dismissAppCrash`, `recordAppRuntimeError`). The Rust backend's panic hook
/// writes `rust-panic.log` into the same folder.
class DesktopDiagnostics {
  DesktopDiagnostics({
    required this.directory,
    int? processId,
    DateTime Function()? now,
    this.maxLogBytes = 1024 * 1024,
    this.keptLogFiles = 3,
    Directory? osCrashReportDirectory,
  }) : _pid = processId ?? pid,
       _now = now ?? DateTime.now,
       osCrashReportDirectory =
           osCrashReportDirectory ?? _defaultOsCrashReportDirectory();

  /// Where the OS writes crash reports for this app: macOS
  /// `~/Library/Logs/DiagnosticReports`. Null where none is known.
  final Directory? osCrashReportDirectory;

  static Directory? _defaultOsCrashReportDirectory() {
    final home = Platform.environment['HOME'];
    if (!Platform.isMacOS || home == null) return null;
    return Directory(p.join(home, 'Library', 'Logs', 'DiagnosticReports'));
  }

  static DesktopDiagnostics? _instance;
  static Future<DesktopDiagnostics?>? _initializing;

  /// The running app's diagnostics; null on mobile and before [initialize].
  static DesktopDiagnostics? get instance => _instance;

  /// Completes when [initialize] has finished: null on mobile or when it
  /// failed.
  static Future<DesktopDiagnostics?> get ready =>
      _initializing ?? Future<DesktopDiagnostics?>.value(_instance);

  static const logFileName = 'mornye.log';
  static const panicLogFileName = 'rust-panic.log';
  static const _markerFileName = 'session.running';
  static const _reportFileName = 'crash-report.json';
  static const _runtimeErrorFileName = 'last-runtime-error.json';
  static const _recentLogLines = 80;

  /// How soon after a runtime error the session must have ended for the
  /// error to explain an unclean exit.
  static const runtimeErrorExitWindow = Duration(seconds: 10);
  static const _panicTailBytes = 16 * 1024;
  static final _frameLog = AppLogger('DesktopFrames');

  final Directory directory;
  final int maxLogBytes;
  final int keptLogFiles;
  final int _pid;
  final DateTime Function() _now;
  RandomAccessFile? _log;
  int _logBytes = 0;
  DateTime? _sessionStart;
  String? _pendingReportId;
  AppLifecycleListener? _lifecycle;
  Timer? _markerRestore;

  File get logFile => File(p.join(directory.path, logFileName));
  File get _marker => File(p.join(directory.path, _markerFileName));
  File get _report => File(p.join(directory.path, _reportFileName));
  File get _runtimeError => File(p.join(directory.path, _runtimeErrorFileName));
  File get _panicLog => File(p.join(directory.path, panicLogFileName));

  /// Desktop startup: detects an unclean previous exit, starts this
  /// session, mirrors buffered log entries into the log file, and clears the
  /// marker when the app is asked to quit.
  static Future<DesktopDiagnostics?> initialize() {
    if (!isDesktopPlatform) return Future<DesktopDiagnostics?>.value(null);
    if (_instance != null) return Future<DesktopDiagnostics?>.value(_instance);
    return _initializing ??= _initializeImpl();
  }

  static Future<DesktopDiagnostics?> _initializeImpl() async {
    try {
      final support = await getApplicationSupportDirectory();
      final diagnostics = DesktopDiagnostics(
        directory: Directory(p.join(support.path, 'logs')),
      );
      await diagnostics._beginSessionAsync(device: _deviceDescription());
      for (final early in LogBuffer().entries) {
        diagnostics.writeEntry(early);
      }
      LogBuffer.fileSink = diagnostics.writeEntry;
      // `kill`, logout and system shutdown ask the app to quit with SIGTERM;
      // that is a clean quit, not a crash.
      if (!Platform.isWindows) {
        ProcessSignal.sigterm.watch().listen((_) {
          diagnostics.endSession();
          exit(0);
        });
      }
      diagnostics._lifecycle = AppLifecycleListener(
        onExitRequested: () async {
          diagnostics.endSession();
          // Another listener may cancel the quit; restore the marker then.
          diagnostics._markerRestore = Timer(
            const Duration(seconds: 3),
            diagnostics._writeMarker,
          );
          return AppExitResponse.exit;
        },
      );
      WidgetsBinding.instance.addTimingsCallback(_recordFrameTimings);
      return _instance = diagnostics;
    } catch (error) {
      debugPrint('Desktop diagnostics unavailable: $error');
      return null;
    }
  }

  static String _deviceDescription() =>
      '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';

  static void _recordFrameTimings(List<FrameTiming> timings) {
    if (!LogBuffer.loggingEnabled ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final message = slowFrameSummary(timings);
    if (message != null) _frameLog.w(message);
  }

  /// At most one line per batch. Idle time between frames is irrelevant.
  @visibleForTesting
  static String? slowFrameSummary(List<FrameTiming> timings) {
    FrameTiming? worst;
    for (final frame in timings) {
      final span = frame.totalSpan;
      if (span >= const Duration(seconds: 1) &&
          (worst == null || span > worst.totalSpan)) {
        worst = frame;
      }
    }
    if (worst == null) return null;
    return 'Slow frame ${worst.totalSpan.inMilliseconds} ms '
        '(vsync delay ${worst.vsyncOverhead.inMilliseconds} ms, '
        'build ${worst.buildDuration.inMilliseconds} ms, '
        'raster ${worst.rasterDuration.inMilliseconds} ms)';
  }

  /// [beginSession] for [initialize]: the OS crash report folder, which can
  /// be large, is read with async I/O instead of blocking the UI isolate.
  Future<void> _beginSessionAsync({required String device}) async {
    await directory.create(recursive: true);
    final previous = _readJson(_marker);
    final osCrash = previous != null && previous['pid'] != _pid
        ? await _osCrashReportSinceAsync(_startedAt(previous))
        : null;
    _beginSession(device, previous, (_) => osCrash);
  }

  /// Turns a leftover marker from another process into a crash report when
  /// that session left evidence of a crash, then writes this session's
  /// marker. A marker alone means a force quit or power loss, which is only
  /// logged. A marker from this process (a debug hot restart) is not a crash.
  void beginSession({required String device}) {
    directory.createSync(recursive: true);
    _beginSession(device, _readJson(_marker), _osCrashReportSince);
  }

  void _beginSession(
    String device,
    Map<String, dynamic>? previous,
    File? Function(int startedAt) osCrashSince,
  ) {
    final start = _now();
    _sessionStart = start;
    _pendingReportId = null;
    var endedWithoutCrash = false;
    if (previous != null && previous['pid'] != _pid) {
      final report = _buildReport(previous, device, osCrashSince);
      if (report != null) {
        _writeJson(_report, report);
        _pendingReportId = report['id'] as String;
      } else {
        endedWithoutCrash = true;
      }
    }
    if (_runtimeError.existsSync() && previous?['pid'] != _pid) {
      _runtimeError.deleteSync();
    }
    _writeMarker();
    _openLog();
    if (endedWithoutCrash) {
      _writeLine(
        '${start.toIso8601String()} [WARN] [Diagnostics] The previous '
        'session ended without quitting (force quit or power loss); no '
        'crash was recorded.',
      );
    }
  }

  /// A clean quit: the next launch reports nothing.
  void endSession() {
    _markerRestore?.cancel();
    try {
      if (_marker.existsSync()) _marker.deleteSync();
    } on FileSystemException {
      // Marker cleanup must never block quitting.
    }
    try {
      _log?.flushSync();
    } on FileSystemException {
      // Log flushing must not block quitting.
    }
  }

  @visibleForTesting
  bool get sessionMarkerExists => _marker.existsSync();

  void _writeMarker() {
    _writeJson(_marker, {
      'pid': _pid,
      'started_at': (_sessionStart ?? _now()).millisecondsSinceEpoch,
      'version': '${AppInfo.version} (${AppInfo.buildNumber})',
    });
  }

  static int _startedAt(Map<String, dynamic> marker) =>
      (marker['started_at'] as num?)?.toInt() ?? 0;

  /// The report for a session that ended without quitting, or null when it
  /// left no evidence of a crash (no Rust panic, no fatal Dart error, no OS
  /// crash report), which means a force quit or power loss.
  Map<String, Object?>? _buildReport(
    Map<String, dynamic> previous,
    String device,
    File? Function(int startedAt) osCrashSince,
  ) {
    final startedAt = _startedAt(previous);
    bool fromSession(DateTime? time) =>
        time != null && time.millisecondsSinceEpoch >= startedAt;
    final panic = fromSession(_modified(_panicLog))
        ? _tail(_panicLog, _panicTailBytes)
        : '';
    var runtime = _readJson(_runtimeError);
    final runtimeAt = (runtime?['timestamp'] as num?)?.toInt();
    final lastLogAt = _modified(logFile)?.millisecondsSinceEpoch;
    if (runtimeAt == null ||
        runtimeAt < startedAt ||
        // The app survives many runtime errors. A session that kept
        // logging long after its last one ended another way, such as a
        // force quit, so that error is not blamed for the exit.
        (lastLogAt != null &&
            lastLogAt - runtimeAt > runtimeErrorExitWindow.inMilliseconds)) {
      runtime = null;
    }
    final osCrash = osCrashSince(startedAt);
    if (panic.isEmpty && runtime == null && osCrash == null) return null;

    final lastActivity = [
      _modified(logFile),
      _modified(_panicLog),
      if (osCrash != null) _modified(osCrash),
      DateTime.fromMillisecondsSinceEpoch(startedAt),
    ].whereType<DateTime>().reduce((a, b) => a.isAfter(b) ? a : b);
    final runtimeError = runtime?['error']?.toString() ?? '';
    final String reason;
    final String description;
    final String trace;
    if (panic.isNotEmpty) {
      reason = 'Rust panic';
      description = panic
          .split('\n')
          .lastWhere(
            (line) => line.contains('panicked at'),
            orElse: () => 'Rust panic',
          )
          .trim();
      trace = panic;
    } else if (osCrash != null) {
      reason = 'App crash';
      description =
          'The system recorded a crash of the previous session '
          '(${p.basename(osCrash.path)}).';
      trace = _tail(osCrash, _panicTailBytes);
    } else {
      reason = 'App error';
      description = runtimeError;
      trace = runtime?['stack']?.toString() ?? '';
    }
    return {
      'id': 'desktop-$startedAt',
      'timestamp': lastActivity.millisecondsSinceEpoch,
      'reason': reason,
      'description': description,
      'version': previous['version']?.toString() ?? '',
      'device': device,
      'trace': trace,
      'runtime_error': runtime?['error']?.toString() ?? '',
      'runtime_stack': runtime?['stack']?.toString() ?? '',
      'recent_logs': _tailLines(logFile, _recentLogLines),
      'shown': false,
    };
  }

  Map<String, dynamic>? pendingCrash() {
    // A report saved for the diagnostics page can be many launches old.
    if (_pendingReportId == null) return null;
    final report = _readJson(_report);
    if (report == null ||
        report['id'] != _pendingReportId ||
        report['shown'] == true) {
      return null;
    }
    return report;
  }

  Map<String, dynamic>? latestCrash() => _readJson(_report);

  void markShown(String id) {
    final report = _readJson(_report);
    if (report == null || report['id'] != id) return;
    _writeJson(_report, {...report, 'shown': true});
  }

  void dismiss(String id) {
    final report = _readJson(_report);
    if (report != null && report['id'] == id) _report.deleteSync();
  }

  /// Context for a later unclean exit, like Android's runtime error record.
  void recordRuntimeError({
    required String error,
    required String stack,
    required String logs,
    bool handled = false,
  }) {
    // Retain caught framework errors in the log without flushing a crash
    // record on the UI thread or overwriting an earlier fatal error.
    if (!handled) {
      _writeJson(_runtimeError, {
        'error': error,
        'stack': stack,
        'logs': logs,
        'timestamp': _now().millisecondsSinceEpoch,
      });
    }
    final level = handled ? 'ERROR' : 'FATAL';
    _writeLine('${_now().toIso8601String()} [$level] [Runtime] $error\n$stack');
  }

  /// [LogBuffer.fileSink]: entries are already redacted and filtered by the
  /// user's logging preference.
  void writeEntry(LogEntry entry) {
    final native = entry.isFromNative ? ' [Native]' : '';
    final error = entry.error == null ? '' : ' | ${entry.error}';
    _writeLine(
      '${entry.timestamp.toIso8601String()} [${entry.level}]$native '
      '[${entry.tag}] ${entry.message}$error',
    );
  }

  void _openLog() {
    try {
      _log = logFile.openSync(mode: FileMode.append);
      _logBytes = _log!.lengthSync();
    } on FileSystemException catch (error) {
      debugPrint('Cannot open desktop log file: $error');
    }
  }

  void _writeLine(String line) {
    final log = _log;
    if (log == null) return;
    try {
      final bytes = utf8.encode('$line\n');
      if (_logBytes > 0 && _logBytes + bytes.length > maxLogBytes) {
        _rotate();
      }
      // Unbuffered: lines reach the OS before a later crash.
      _log!.writeFromSync(bytes);
      _logBytes += bytes.length;
    } on FileSystemException {
      // Logging must never fail the caller.
    }
  }

  /// `mornye.log` becomes `mornye.1.log`; the oldest file is removed.
  void _rotate() {
    _log?.closeSync();
    _log = null;
    String rotated(int index) =>
        p.join(directory.path, index == 0 ? logFileName : 'mornye.$index.log');
    final oldest = File(rotated(keptLogFiles - 1));
    if (oldest.existsSync()) oldest.deleteSync();
    for (var index = keptLogFiles - 2; index >= 0; index--) {
      final file = File(rotated(index));
      if (file.existsSync()) file.renameSync(rotated(index + 1));
    }
    _openLog();
  }

  @visibleForTesting
  Future<void> close() async {
    _markerRestore?.cancel();
    _lifecycle?.dispose();
    await _log?.close();
    _log = null;
  }

  /// Async variant used during desktop startup so enumerating
  /// `~/Library/Logs/DiagnosticReports` does not block the UI isolate.
  Future<File?> _osCrashReportSinceAsync(int startedAt) async {
    final folder = osCrashReportDirectory;
    if (folder == null) return null;
    final executable = p.basenameWithoutExtension(Platform.resolvedExecutable);
    File? newest;
    DateTime? newestTime;
    try {
      if (!await folder.exists()) return null;
      await for (final entity in folder.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final isReport = name.endsWith('.ips') || name.endsWith('.crash');
        if (!isReport || !name.startsWith('$executable-')) continue;
        DateTime modified;
        try {
          modified = await entity.lastModified();
        } on FileSystemException {
          continue;
        }
        if (modified.millisecondsSinceEpoch < startedAt) continue;
        if (newestTime == null || modified.isAfter(newestTime)) {
          newest = entity;
          newestTime = modified;
        }
      }
    } on FileSystemException {
      return null;
    }
    return newest;
  }

  /// The newest OS crash report for this app written since [startedAt].
  File? _osCrashReportSince(int startedAt) {
    final folder = osCrashReportDirectory;
    if (folder == null) return null;
    final executable = p.basenameWithoutExtension(Platform.resolvedExecutable);
    File? newest;
    DateTime? newestTime;
    try {
      if (!folder.existsSync()) return null;
      for (final entity in folder.listSync()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final isReport = name.endsWith('.ips') || name.endsWith('.crash');
        if (!isReport || !name.startsWith('$executable-')) continue;
        final modified = _modified(entity);
        if (modified == null || modified.millisecondsSinceEpoch < startedAt) {
          continue;
        }
        if (newestTime == null || modified.isAfter(newestTime)) {
          newest = entity;
          newestTime = modified;
        }
      }
    } on FileSystemException {
      return null;
    }
    return newest;
  }

  static DateTime? _modified(File file) {
    try {
      return file.existsSync() ? file.lastModifiedSync() : null;
    } on FileSystemException {
      return null;
    }
  }

  static String _tail(File file, int maxBytes) {
    try {
      final handle = file.openSync();
      try {
        final length = handle.lengthSync();
        final start = length > maxBytes ? length - maxBytes : 0;
        handle.setPositionSync(start);
        return utf8.decode(
          handle.readSync(length - start),
          allowMalformed: true,
        );
      } finally {
        handle.closeSync();
      }
    } on FileSystemException {
      return '';
    }
  }

  static String _tailLines(File file, int lines) {
    final text = _tail(file, 64 * 1024).trimRight();
    if (text.isEmpty) return '';
    final all = text.split('\n');
    return all.skip(all.length > lines ? all.length - lines : 0).join('\n');
  }

  static Map<String, dynamic>? _readJson(File file) {
    try {
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is Map<String, dynamic> ? decoded : null;
    } on Object {
      return null;
    }
  }

  static void _writeJson(File file, Map<String, Object?> value) {
    try {
      final staging = File('${file.path}.tmp');
      staging.writeAsStringSync(jsonEncode(value), flush: true);
      staging.renameSync(file.path);
    } on FileSystemException {
      // Diagnostics are best effort.
    }
  }
}
