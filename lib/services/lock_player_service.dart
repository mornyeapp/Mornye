import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/services/lock_player_feed.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether Android lets the player come over its lock screen. [maker] is true
/// on phones whose maker asks for a second permission that apps cannot read.
typedef LockPlayerPermission = ({bool allowed, bool maker});

/// Gives the player to the page over Android's lock screen, which runs in an
/// engine of its own, and does what its buttons ask. The native side decides
/// when the page shows. A computer left alone reads the same [feed].
class LockPlayerService {
  LockPlayerService({
    MethodChannel channel = const MethodChannel('com.zarz.mornye/lock_player'),
    LockPlayerFeed? feed,
    bool? android,
    bool? desktop,
    Future<String> Function()? files,
  }) : _channel = channel,
       feed = feed ?? LockPlayerFeed(),
       _android = android ?? defaultTargetPlatform == TargetPlatform.android,
       _desktop = desktop ?? isDesktopPlatform,
       _files = files ?? _support;

  static final instance = LockPlayerService();
  static final _log = AppLogger('LockPlayer');

  final MethodChannel _channel;
  final LockPlayerFeed feed;
  final bool _android;
  final bool _desktop;

  /// The folder with the pictures and the letters of the app.
  final Future<String> Function() _files;
  static Future<String> _support() async =>
      (await getApplicationSupportDirectory()).path;

  /// Leaves out the motion that never ends, on a slow phone.
  set calm(bool value) {
    if (value == _calm) return;
    _calm = value;
    if (_settings != null) unawaited(refresh());
  }

  bool _calm = false;

  /// The app's light or dark theme, its style, its color and the letters it
  /// is written in, read from its settings while the app itself is closed.
  void setTheme(
    String mode,
    AppThemeStyle style, {
    int? color,
    AccentPalette? palette,
    String? font,
  }) {
    if (mode == _theme &&
        style == _style &&
        color == _color &&
        palette == _palette &&
        font == _font) {
      return;
    }
    _theme = mode;
    _style = style;
    _color = color;
    _palette = palette;
    _font = font;
    unawaited(refresh());
  }

  String? _theme;
  AppThemeStyle? _style;
  int? _color;
  AccentPalette? _palette;
  String? _font;

  /// The lock screen in use, read as the theme is while the app is closed.
  void setLook(PlayerLook look) {
    if (look == _own) return;
    _own = look;
    unawaited(refresh());
  }

  PlayerLook? _own;

  static PlayerLook? _savedLook(SharedPreferences prefs) {
    final saved = prefs.getString(LookKind.lock.prefsKey);
    if (saved == null) return null;
    try {
      return PlayerLooks.fromJson(jsonDecode(saved), LookKind.lock).look;
    } on FormatException {
      return null;
    }
  }

  /// The letters the app is written in: `system`, the id of a font people
  /// added, or empty for the app's own.
  static String fontOf({required bool system, required String custom}) =>
      custom.isNotEmpty ? custom : (system ? 'system' : '');

  AppSettings? _settings;
  Map<String, Object?>? _look;
  String? _film;
  bool _follows = false;

  void configure(AppSettings settings) {
    _settings = settings;
    final look = settings.lockPlayer;
    final wanted = look.enabled && (_android || _desktop);
    feed
      ..preference = settings.lockScreenLyricsPreference
      ..active = wanted;
    if (!_android) return;
    if (wanted && !_follows) {
      _follows = true;
      _channel.setMethodCallHandler(_called);
      feed.state.addListener(_stateChanged);
      feed.lyrics.addListener(_lyricsChanged);
      _stateChanged();
      _lyricsChanged();
    } else if (!wanted && _follows) {
      _follows = false;
      feed.state.removeListener(_stateChanged);
      feed.lyrics.removeListener(_lyricsChanged);
    }
    unawaited(refresh());
  }

  /// Tells the native side how the page looks, once that changed.
  Future<void> refresh() async {
    if (!_android) return;
    final prefs = await SharedPreferences.getInstance();
    final settings = _settings;
    if (settings == null) return;
    final style =
        _style ?? themeStyleFromString(prefs.getString(kThemeStyleKey));
    final mornye =
        settings.lockPlayer.design.within(style) == AppThemeStyle.mornye;
    final chosen = _own ?? _savedLook(prefs);
    final own = mornye || chosen == null || lockStyleOf(chosen) != null
        ? null
        : chosen;
    feed.listFor(own, quickSkip: own == null);
    final look = <String, Object?>{
      ...settings.lockPlayer.toJson(),
      'mornye': mornye,
      'locale': settings.locale,
      'theme': _theme ?? prefs.getString(kThemeModeKey) ?? '',
      'calm': _calm,
      // Lock screens are only put together in the Material style.
      'customize': !mornye && style == AppThemeStyle.material,
      if (own != null) ...{
        'own': jsonEncode(own.toJson()),
        'files': await _files(),
        'color': _color ?? prefs.getInt(kSeedColorKey) ?? kDefaultSeedColor,
        'palette':
            (_palette ??
                    accentPaletteFromString(prefs.getString(kAccentPaletteKey)))
                .name,
        'font':
            _font ??
            fontOf(
              system: prefs.getBool(kUseSystemFontKey) ?? false,
              custom: prefs.getString(kCustomFontIdKey) ?? '',
            ),
      },
    };
    // Off from the start needs no word to the native side.
    if (_look == null && !settings.lockPlayer.enabled) return;
    if (mapEquals(look, _look)) return;
    _look = look;
    await _send('look', look);
  }

  /// The video of the current song's cover, or null.
  void setFilm(String? path) {
    if (_film == path) return;
    _film = path;
    unawaited(_send('film', path));
  }

  Future<LockPlayerPermission> permission() async {
    final answer = await _ask<Map<Object?, Object?>>('permission');
    return (
      allowed: answer?['allowed'] == true,
      maker: answer?['maker'] == true,
    );
  }

  /// Opens Android's page where the person allows it.
  Future<void> askPermission() => _ask<void>('askPermission');

  /// Opens the phone's own page about the app.
  Future<void> openAppInfo() => _ask<void>('appInfo');

  Future<Object?> _called(MethodCall call) async {
    if (call.method != 'command' || call.arguments is! Map) return null;
    final arguments = call.arguments as Map<Object?, Object?>;
    try {
      await feed.command(
        arguments['name'] as String? ?? '',
        (arguments['value'] as num? ?? 0).toInt(),
        switch (arguments) {
          {'index': final int index, 'id': final String id} => (
            index: index,
            id: id,
          ),
          _ => null,
        },
      );
    } catch (error) {
      _log.w('The lock screen player asked in vain: $error');
    }
    return null;
  }

  void _stateChanged() => unawaited(_send('state', feed.state.value.toMap()));

  void _lyricsChanged() =>
      unawaited(_send('lyrics', feed.lyrics.value.toMap()));

  Future<void> _send(String method, Object? value) async {
    if (!_android) return;
    await _ask<void>(method, value);
  }

  Future<T?> _ask<T>(String method, [Object? value]) async {
    try {
      return await _channel.invokeMethod<T>(method, value);
    } on MissingPluginException {
      // No lock screen page here.
    } on PlatformException catch (error) {
      _log.w('The lock screen page refused $method: ${error.code}');
    }
    return null;
  }
}
