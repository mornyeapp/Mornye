import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/services/apk_downloader.dart';
import 'package:mornye/services/desktop_diagnostics.dart';
import 'package:mornye/services/desktop_updater.dart';
import 'package:mornye/services/media_kit_playback_deck.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/services/update_progress_notifications.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('UpdateDownload');

enum UpdatePhase { offer, downloading, failed, ready }

/// The download of a new version. It belongs to the app, not to the prompt
/// that began it, so it goes on when that is closed.
class UpdateDownload extends ChangeNotifier {
  UpdateDownload._();

  static final instance = UpdateDownload._();

  // Often enough for a number that runs, however small the chunks are.
  static const _tellEvery = Duration(milliseconds: 100);

  /// Without a byte for this long, the time left is no longer true.
  static const _quietAfter = Duration(seconds: 5);

  UpdateInfo? _info;
  UpdatePhase _phase = UpdatePhase.offer;
  int _received = 0;
  int _total = 0;
  int _kept = 0;
  String? _path;
  http.Client? _client;
  bool _stopping = false;
  Future<void>? _running;
  final _told = Stopwatch();
  final _pace = _Pace();
  Timer? _quiet;

  /// How many prompts on screen show it by themselves.
  int _watchers = 0;

  UpdateInfo? get info => _info;
  UpdatePhase get phase => _phase;
  int get received => _received;

  /// Zero while the length is not known.
  int get total => _total;

  /// What a failed download has kept to go on from.
  int get kept => _kept;

  double? get share =>
      _total > 0 ? (_received / _total).clamp(0.0, 1.0).toDouble() : null;

  /// How long it will still take, once its pace is known.
  Duration? get left => _phase == UpdatePhase.downloading && _total > 0
      ? _pace.timeFor(_total - _received)
      : null;

  /// How far the download of [version] is.
  UpdatePhase phaseOf(String version) =>
      _info?.version == version ? _phase : UpdatePhase.offer;

  void watch() => _watchers++;
  void unwatch() => _watchers--;

  bool get _isSeen =>
      _watchers > 0 &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  Future<void> start(UpdateInfo info) async {
    if (_phase == UpdatePhase.downloading) return;
    if (_info?.version != info.version) _kept = 0;
    _info = info;
    _phase = UpdatePhase.downloading;
    _received = _kept;
    _total = info.size ?? 0;
    _path = null;
    notifyListeners();
    // One that was just stopped may still be closing its file.
    await _running;
    if (_phase != UpdatePhase.downloading) return;
    final run = _run(info);
    _running = run;
    await run;
  }

  /// Ends the transfer. The next one goes on from what is there, on Android.
  void stop() {
    if (_phase != UpdatePhase.downloading) return;
    _stopping = true;
    _phase = UpdatePhase.offer;
    _quiet?.cancel();
    _client?.close();
    notifyListeners();
  }

  Future<void> _run(UpdateInfo info) async {
    _stopping = false;
    _pace.reset();
    _told
      ..reset()
      ..start();
    // Closing the client is how a transfer is stopped.
    final client = _client = http.Client();
    String? path;
    try {
      path = info.hasDesktopPackage
          ? (await DesktopUpdater(
              client: client,
            ).download(info, onProgress: _progressed)).path
          : await _fetchApk(info, client);
    } catch (error) {
      // DesktopUpdater logs the cause.
      _log.w('Update download ended: $error');
    } finally {
      client.close();
      _client = null;
      _quiet?.cancel();
      _told.stop();
    }
    _kept = path != null || info.hasDesktopPackage
        ? 0
        : await ApkDownloader.keptBytes(
            url: info.apkDownloadUrl!,
            version: info.version,
          );
    if (_stopping) {
      _stopping = false;
      await _clearNotice(info);
      return;
    }
    if (path != null) {
      _path = path;
      _received = _total;
    } else if (_kept > 0) {
      _received = _kept;
    }
    _phase = path != null ? UpdatePhase.ready : UpdatePhase.failed;
    notifyListeners();
    await _notify(info);
  }

  void _progressed(int received, int total) {
    if (_stopping) return;
    _received = received;
    if (total > 0) _total = total;
    _pace.add(received);
    _quiet?.cancel();
    _quiet = Timer(_quietAfter, () {
      _pace.reset();
      notifyListeners();
    });
    if (_told.elapsed < _tellEvery && received != total) return;
    _told.reset();
    notifyListeners();
  }

  Future<String?> _fetchApk(UpdateInfo info, http.Client client) async {
    final notifications = NotificationService();
    // Without a foreground service the download freezes when the screen
    // turns off; its notification then carries the progress.
    await notifications.beginUpdateDownloadWork(version: info.version);
    final progress = UpdateProgressNotifications(
      (received, total) => notifications.showUpdateDownloadProgress(
        version: info.version,
        received: received,
        total: total,
      ),
    );
    try {
      return await ApkDownloader.downloadApk(
        url: info.apkDownloadUrl!,
        version: info.version,
        expectedSha256: info.apkSha256,
        client: client,
        onProgress: (received, total) {
          _progressed(received, total);
          progress.update(received, total);
        },
      );
    } finally {
      await progress.finish();
      await notifications.endBackgroundWork(
        NotificationService.updateDownloadWorkKind,
      );
    }
  }

  Future<void> _clearNotice(UpdateInfo info) async {
    if (info.hasDesktopPackage) return;
    await NotificationService().cancelUpdateNotification();
  }

  /// Android tells how it ended, unless a prompt on screen does.
  Future<void> _notify(UpdateInfo info) async {
    if (info.hasDesktopPackage) return;
    final notifications = NotificationService();
    await notifications.cancelUpdateNotification();
    if (_isSeen) return;
    await (_phase == UpdatePhase.ready
        ? notifications.showUpdateDownloadComplete(version: info.version)
        : notifications.showUpdateDownloadFailed(version: info.version));
  }

  /// Whether the app has to close for what comes after [apply].
  bool get closesApp => _info?.installKind != UpdateInstallKind.apk;

  /// Hands what was downloaded to the system: Android's installer, the
  /// Windows installer, the disk image, or the new AppImage in its place.
  Future<void> apply() async {
    final info = _info;
    final path = _path;
    if (info == null || path == null) return;
    switch (info.installKind) {
      case UpdateInstallKind.apk:
        await _clearNotice(info);
        await ApkDownloader.installApk(path);
      case UpdateInstallKind.windowsInstaller:
        await DesktopUpdater().startWindowsInstaller(File(path));
      case UpdateInstallKind.macosDiskImage:
        await DesktopUpdater().openDiskImage(File(path));
      case UpdateInstallKind.linuxAppImage:
        await DesktopUpdater().replaceAppImage(File(path), info.appImagePath!);
      case UpdateInstallKind.releasePage:
        break;
    }
  }

  /// Closes the app for its new version; an AppImage starts again by itself.
  Future<void> leave() async {
    final info = _info;
    if (info?.installKind == UpdateInstallKind.linuxAppImage) {
      await DesktopUpdater().restartAppImage(info!.appImagePath!);
    }
    // `exit` asks nobody, so the audio device is given back here. A planned
    // quit, so the next launch reports no crash.
    if (isDesktopPlatform) {
      await MediaKitPlaybackDeck.releaseOutputs();
      DesktopDiagnostics.instance?.endSession();
    }
    exit(0);
  }

  Future<void> install() async {
    await apply();
    if (closesApp) await leave();
  }

  @visibleForTesting
  void debugSet(
    UpdateInfo? info,
    UpdatePhase phase, {
    int received = 0,
    int total = 0,
    int kept = 0,
    String? path,
  }) {
    _quiet?.cancel();
    _info = info;
    _phase = phase;
    _received = received;
    _total = total;
    _kept = kept;
    _path = path;
    _running = null;
    notifyListeners();
  }
}

/// How fast bytes come in, evened out so the time left does not jump.
class _Pace {
  static const _every = Duration(milliseconds: 400);

  final _clock = Stopwatch();
  int? _last;
  double _bytesPerSecond = 0;
  int _samples = 0;

  void reset() {
    _clock
      ..reset()
      ..start();
    _last = null;
    _bytesPerSecond = 0;
    _samples = 0;
  }

  void add(int received) {
    final last = _last;
    if (last == null) {
      _last = received;
      _clock.reset();
      return;
    }
    if (_clock.elapsed < _every) return;
    final now = (received - last) / (_clock.elapsedMicroseconds / 1e6);
    _clock.reset();
    _last = received;
    _samples++;
    _bytesPerSecond += (now - _bytesPerSecond) / math.min(_samples, 6);
  }

  Duration? timeFor(int bytes) => _samples < 3 || _bytesPerSecond < 1
      ? null
      : Duration(milliseconds: (bytes / _bytesPerSecond * 1000).round());
}
