/// The page over Android's lock screen. It runs in an engine of its own that
/// starts and ends with the page, so it reads no settings and no files of the
/// app: everything it shows comes from the app's engine, through the activity.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/l10n/supported_locales.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/widgets/lock_player/lock_player_stage.dart';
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
  Map<Object?, Object?> _look = const {};
  LockPlayerState _state = const LockPlayerState();
  LockPlayerLyrics _lyrics = LockPlayerLyrics.none;
  String? _film;
  bool _awake = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.channel.setMethodCallHandler(_called);
    unawaited(_ask('ready'));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.channel.setMethodCallHandler(null);
    super.dispose();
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
      case 'show' when value is Map:
        setState(() {
          for (final MapEntry(:key, :value) in value.entries) {
            _take(key, value);
          }
        });
    }
    return null;
  }

  void _take(Object? key, Object? value) {
    switch ((key, value)) {
      case ('look', final Map<Object?, Object?> look):
        _look = look;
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
    return ColoredBox(
      color: const Color(0xff000000),
      child: _state.song == null
          ? const SizedBox.expand()
          : Directionality(
              textDirection: TextDirection.ltr,
              child: Localizations(
                locale: locale,
                delegates: appLocalizationsDelegates,
                child: LockPlayerStage(
                  viewKey: _view,
                  state: _state,
                  lyrics: _lyrics,
                  look: look,
                  light: light,
                  mornye: _look['mornye'] == true,
                  film: _film,
                  awake: _awake,
                  calm: _look['calm'] == true,
                  onCommand: (command, [value = 0]) => unawaited(
                    _ask('command', {'name': command.name, 'value': value}),
                  ),
                  onUnlock: () => unawaited(_ask('unlock')),
                  onAside: () => unawaited(_ask('aside')),
                ),
              ),
            ),
    );
  }
}
