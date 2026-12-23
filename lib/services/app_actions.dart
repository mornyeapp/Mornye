import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/logger.dart';

/// What can be asked of the app without opening a page first: from its icon,
/// Quick Settings, Siri, or the computer's Dock and taskbar.
enum AppAction {
  shuffle,
  loved,
  recognize,
  search;

  static AppAction? parse(Object? id) {
    for (final action in values) {
      if (action.name == id) return action;
    }
    return null;
  }

  String title(AppLocalizations l10n) => switch (this) {
    shuffle => l10n.nowPlayingShuffleLibrary,
    loved => l10n.appActionLoved,
    recognize => l10n.appActionRecognize,
    search => l10n.mornyeSearch,
  };
}

/// Carries [AppAction]s from the system to the app through
/// `com.zarz.mornye/app_actions`. The native side keeps what it is asked
/// before `ready` and shows the titles it is sent, in the app's language.
class AppActionService {
  AppActionService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('com.zarz.mornye/app_actions');

  static final instance = AppActionService();
  static final _log = AppLogger('AppActions');

  final MethodChannel _channel;
  Map<String, String>? _titles;

  /// [onAction] answers whether it found something to do; [onPlay] plays
  /// what a spoken request names, or goes on playing when it names nothing.
  Future<void> initialize({
    required Future<bool> Function(AppAction action) onAction,
    required Future<void> Function(String query, Map<String, dynamic> extras)
    onPlay,
  }) async {
    _channel.setMethodCallHandler((call) async {
      try {
        switch (call.method) {
          case 'run':
            final action = AppAction.parse(call.arguments);
            return action != null && await onAction(action);
          case 'play':
            final arguments = call.arguments;
            final request = arguments is Map
                ? arguments.cast<String, dynamic>()
                : const <String, dynamic>{};
            final extras = request['extras'];
            await onPlay(
              request['query']?.toString() ?? '',
              extras is Map ? extras.cast<String, dynamic>() : const {},
            );
            return true;
        }
      } catch (error) {
        _log.w('${call.method} failed: $error');
      }
      return false;
    });
    await _send('ready');
  }

  /// Names the actions in the app's language, where the system lists them.
  Future<void> setTitles(AppLocalizations l10n) async {
    final titles = {
      for (final action in AppAction.values) action.name: action.title(l10n),
    };
    if (_titles?.toString() == titles.toString()) return;
    _titles = titles;
    await _send('titles', titles);
  }

  Future<void> _send(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Tests and systems without such a list.
    } on PlatformException catch (error) {
      _log.w('$method failed: ${error.code}');
    }
  }
}
