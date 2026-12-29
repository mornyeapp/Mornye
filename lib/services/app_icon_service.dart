import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';

@immutable
class AppIconPlatformState {
  const AppIconPlatformState({
    required this.supported,
    required this.icon,
    required this.applied,
    this.opening = AppIconVariant.brand,
  });

  static const unsupported = AppIconPlatformState(
    supported: false,
    icon: AppIconVariant.brand,
    applied: true,
  );

  final bool supported;
  final AppIconVariant icon;

  /// False on Android while the switch waits for the person to leave the app.
  final bool applied;

  /// The icon whose colors the system shows while the app starts next time.
  final AppIconVariant opening;

  static AppIconPlatformState fromMap(Object? value) {
    if (value is! Map) return unsupported;
    return AppIconPlatformState(
      supported: value['supported'] == true,
      icon: AppIconVariant.fromId(value['icon'] as String?),
      applied: value['applied'] != false,
      opening: AppIconVariant.fromId(value['opening'] as String?),
    );
  }
}

/// The launcher icon through `com.zarz.mornye/app_icon`: activity aliases on
/// Android, alternate icons on iOS. Computers and TVs have no choice.
class AppIconService {
  AppIconService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('com.zarz.mornye/app_icon') {
    _channel.setMethodCallHandler(_handle);
  }

  static final instance = AppIconService();

  final MethodChannel _channel;

  /// Android 8+ and iOS phones and tablets; the platform has the last word.
  static bool get platformOffers =>
      !kIsWeb &&
      !isDesktopPlatform &&
      !isAndroidTv &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<AppIconPlatformState> state() => _call('state');

  Future<AppIconPlatformState> choose(AppIconVariant icon) =>
      _call('choose', icon.id);

  Future<AppIconPlatformState> _call(String method, [Object? argument]) async {
    if (!platformOffers) return AppIconPlatformState.unsupported;
    try {
      return AppIconPlatformState.fromMap(
        await _channel.invokeMethod<Object?>(method, argument),
      );
    } on MissingPluginException {
      return AppIconPlatformState.unsupported;
    } on PlatformException catch (error) {
      debugPrint('App icon $method failed: ${error.message}');
      return AppIconPlatformState.unsupported;
    }
  }

  Future<Object?> _handle(MethodCall call) async {
    if (call.method == 'taskRemovalAhead') _taskRemovalAheadAt = _now();
    if (call.method == 'openingShown' && !_openingShown.isCompleted) {
      _openingShown.complete();
    }
    return null;
  }

  final _openingShown = Completer<void>();

  /// Done once Android starts to take its splash screen off the app.
  Future<void> get openingShown => _openingShown.future;

  // Android removes the task started from the old launcher entry; the
  // playback service then hears of a task removal the person did not make.
  static DateTime? _taskRemovalAheadAt;
  static const _taskRemovalWindow = Duration(seconds: 10);

  @visibleForTesting
  static DateTime Function() debugNow = DateTime.now;
  static DateTime _now() => debugNow();

  /// Whether a task removal now comes from an icon switch, not from Recents.
  static bool taskRemovalFromIconChange() {
    final at = _taskRemovalAheadAt;
    return at != null && _now().difference(at) < _taskRemovalWindow;
  }

  @visibleForTesting
  static void debugReset() {
    _taskRemovalAheadAt = null;
    debugNow = DateTime.now;
  }
}
