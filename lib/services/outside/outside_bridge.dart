import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/services/outside/notice.dart';
import 'package:mornye/utils/logger.dart';

/// Android draws the app's notices and widgets itself, also while no page of
/// the app is open (OutsideNotices there).
abstract final class OutsideBridge {
  static const channel = MethodChannel('com.zarz.mornye/outside');
  static final _log = AppLogger('Outside');

  static bool get _draws =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> _send(String method, [Object? values]) async {
    if (!_draws) return false;
    try {
      await channel.invokeMethod<void>(method, values);
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      _log.w('$method failed: ${error.code}');
      return false;
    }
  }

  static Future<bool> setLook(OutsideLook look, WidgetDress dress) =>
      _send('look', look.toNative(dress));

  /// False when Android could not draw it.
  static Future<bool> show(Notice notice) => _send('show', notice.toNative());

  static Future<bool> showDownloadsDone({
    required List<RunSong> done,
    required List<RunSong> lost,
  }) => _send('downloadsDone', {
    'done': [for (final song in done) song.toNative()],
    'lost': [for (final song in lost) song.toNative()],
  });

  /// The downloads widget has nothing to show any more.
  static Future<bool> clearDownloads() => _send('downloadsCleared');

  /// Looks for a new version once a day from now on; null stops that.
  static Future<bool> checkVersions(Map<String, String>? values) =>
      _send('versionCheck', values);

  /// The app itself has told of [version]; no notice needs to.
  static Future<bool> toldVersion(String version) =>
      _send('versionTold', version);

  /// The version the person skipped from its notice.
  static Future<String?> skippedVersion() async {
    if (!_draws) return null;
    try {
      return await channel.invokeMethod<String>('skippedVersion');
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      _log.w('skippedVersion failed: ${error.code}');
      return null;
    }
  }
}
