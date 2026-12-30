/// The page over Android's lock screen. Its engine can start before the
/// activity attaches. The app's engine supplies the first picture and updates.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/l10n/supported_locales.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/theme_settings.dart' show accentPaletteFromString;
import 'package:mornye/services/custom_font_service.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/lock_player/lock_player_stage.dart';
import 'package:mornye/widgets/lock_player/lock_look_page.dart';
import 'package:mornye/widgets/lock_player/lock_player_view.dart';

/// Called by `lockScreenMain` in `main.dart`.
void runLockScreen() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  // The page is told everything by the app's engine and reads no provider.
  // ignore: riverpod_lint/missing_provider_scope
  runApp(const LockScreenApp());
}

class LockScreenApp extends StatefulWidget {
  const LockScreenApp({
    super.key,
    this.channel = const MethodChannel('com.zarz.mornye/lock_page'),
  });

  final MethodChannel channel;

  @override
  State<LockScreenApp> createState() => _LockScreenAppState();
}

class _LockScreenAppState extends State<LockScreenApp>
    with WidgetsBindingObserver {
  final _view = GlobalKey<LockPlayerViewState>();
  final _ownView = GlobalKey<LockLookPageState>();
  Map<Object?, Object?> _look = const {};
  LockPlayerState _state = const LockPlayerState();
  LockPlayerLyrics _lyrics = LockPlayerLyrics.none;
  String? _film;
  bool _awake = false;
  bool _waitingForPicture = true;

  /// The lock screen people put together, and the letters it is written in.
  PlayerLook? _own;
  String? _family;
  (Object, ThemeData)? _theme;

  @override
  void initState() {
    super.initState();
    // Android reveals this surface on its first frame. Wait for both parts
    // of the initial snapshot so neither black nor a default look flashes.
    WidgetsBinding.instance.deferFirstFrame();
    WidgetsBinding.instance.addObserver(this);
    widget.channel.setMethodCallHandler(_called);
    unawaited(_ask('ready'));
  }

  @override
  void dispose() {
    _releaseFirstFrame();
    WidgetsBinding.instance.removeObserver(this);
    widget.channel.setMethodCallHandler(null);
    super.dispose();
  }

  void _releaseFirstFrame() {
    if (!_waitingForPicture) return;
    _waitingForPicture = false;
    WidgetsBinding.instance.allowFirstFrame();
  }

  // The phone's theme and language can change under the page.
  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  void didChangeLocales(List<Locale>? locales) => setState(() {});

  /// The back gesture steps aside, as pulling the page down does.
  @override
  Future<bool> didPopRoute() async {
    await _ask('aside');
    return true;
  }

  Future<Object?> _called(MethodCall call) async {
    final value = call.arguments;
    switch (call.method) {
      case 'settle':
        _view.currentState?.settle();
        _ownView.currentState?.settle();
      case 'show' when value is Map:
        setState(() {
          for (final MapEntry(:key, :value) in value.entries) {
            _take(key, value);
          }
        });
        if (_look.isNotEmpty && _state.song != null) _releaseFirstFrame();
    }
    return null;
  }

  void _take(Object? key, Object? value) {
    switch ((key, value)) {
      case ('look', final Map<Object?, Object?> look):
        _look = look;
        _readOwn();
      case ('state', final Map<Object?, Object?> state):
        _state = LockPlayerState.fromMap(state);
      case ('lyrics', final Map<Object?, Object?> lyrics):
        _lyrics = LockPlayerLyrics.fromMap(lyrics);
      case ('film', final String? film):
        _film = film;
      case ('awake', final bool awake):
        _awake = awake;
    }
  }

  String? _files;
  String? _font;

  void _readOwn() {
    final (own, files) = (_look['own'], _look['files']);
    if (own is! String || files is! String) {
      _own = null;
      return;
    }
    if (files != _files) {
      _files = files;
      LookPictures.instance = LookPictures(
        directory: () async => Directory('$files/player_pictures'),
      );
    }
    _own = lockLookFrom(jsonDecode(own));
    final font = _look['font'];
    if (font is! String || font == _font) return;
    _font = font;
    _family = null;
    unawaited(
      CustomFontService(
        directory: () async => Directory('$files/custom_fonts'),
      ).restore(font).then((family) {
        if (mounted && font == _font) setState(() => _family = family);
      }),
    );
  }

  ThemeData _themeOf({required bool light}) {
    final (color, palette) = (_look['color'], _look['palette']);
    final key = (light, color, palette, _font, _family);
    if (_theme case (final known, final theme) when known == key) return theme;
    final scheme = AppTheme.seedScheme(
      color is int ? Color(color) : AppTheme.defaultSeedColor,
      light ? Brightness.light : Brightness.dark,
      palette: accentPaletteFromString(palette is String ? palette : null),
    );
    final system = _font == 'system';
    final theme = light
        ? AppTheme.light(
            dynamicScheme: scheme,
            useSystemFont: system,
            fontFamily: _family,
          )
        : AppTheme.dark(
            dynamicScheme: scheme,
            useSystemFont: system,
            fontFamily: _family,
          );
    _theme = (key, theme);
    return theme;
  }

  Future<void> _ask(String method, [Object? value]) async {
    try {
      await widget.channel.invokeMethod<void>(method, value);
    } on MissingPluginException {
      // The page is on its way out.
    } on PlatformException {
      // Nothing to do about it here.
    }
  }

  @override
  Widget build(BuildContext context) {
    final platform = WidgetsBinding.instance.platformDispatcher;
    final light = switch (_look['theme']) {
      'light' => true,
      'dark' => false,
      _ => platform.platformBrightness == Brightness.light,
    };
    final setting = _look['locale'];
    final locale = resolveSupportedLocale(
      localeFromSetting(setting is String ? setting : '') ??
          platform.locales.firstOrNull,
      filteredSupportedLocales,
    );
    final look = LockPlayerLook.fromJson(Map<String, dynamic>.from(_look));
    final own = _own;
    final calm = _look['calm'] == true;
    return ColoredBox(
      color: const Color(0xff000000),
      child: _waitingForPicture || _state.song == null
          ? const SizedBox.expand()
          : Directionality(
              textDirection: TextDirection.ltr,
              child: Localizations(
                locale: locale,
                delegates: appLocalizationsDelegates,
                child: MaterialMotionScope(
                  tier: calm
                      ? MaterialMotionTier.low
                      : MaterialMotionTier.flagship,
                  child: LockPlayerStage(
                    viewKey: _view,
                    ownKey: _ownView,
                    state: _state,
                    lyrics: _lyrics,
                    look: look,
                    light: light,
                    own: own == null ? null : (own, _themeOf(light: light)),
                    mornye: _look['mornye'] == true,
                    film: _film,
                    awake: _awake,
                    calm: calm,
                    onCommand: (command, [value = 0, target]) => unawaited(
                      _ask('command', {
                        'name': command.name,
                        'value': value,
                        if (target != null) ...{
                          'index': target.index,
                          'id': target.song?.id,
                        },
                      }),
                    ),
                    onUnlock: () => unawaited(_ask('unlock')),
                    onAside: () => unawaited(_ask('aside')),
                    onCustomize: _look['customize'] == true
                        ? () => unawaited(_ask('customize'))
                        : null,
                  ),
                ),
              ),
            ),
    );
  }
}
