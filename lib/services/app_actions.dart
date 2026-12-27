import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/notification_link.dart';
import 'package:mornye/services/platform_bridge.dart';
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

/// The buttons beside a run of downloads in the system's own progress.
enum DownloadControl {
  pause,
  resume,
  cancel;

  static DownloadControl? parse(Object? id) {
    for (final control in values) {
      if (control.name == id) return control;
    }
    return null;
  }
}

/// Plays what an assistant asks for in words and names the song; null when it
/// finds no music.
typedef AssistantPlay =
    Future<({String title, String artist})?> Function(
      String query,
      Map<String, dynamic> extras,
    );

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
  AssistantPlay? _onAsk;
  bool _initialized = false;

  /// Answers assistants, also while the player runs without the app's pages.
  /// [initialize] takes over the other requests once they are up.
  Future<void> answerAssistant(AssistantPlay onAsk) async {
    _onAsk = onAsk;
    if (_initialized) return;
    _channel.setMethodCallHandler(
      (call) async => call.method == 'ask' ? await _ask(call.arguments) : false,
    );
    await _send('playerReady');
  }

  Future<Map<String, String>?> _ask(Object? arguments) async {
    try {
      final (query, extras) = _spoken(arguments);
      final song = await _onAsk?.call(query, extras);
      if (song == null) return null;
      return {'title': song.title, 'artist': song.artist};
    } catch (error) {
      _log.w('ask failed: $error');
      return null;
    }
  }

  static (String, Map<String, dynamic>) _spoken(Object? arguments) {
    final request = arguments is Map ? arguments : const <Object?, Object?>{};
    final extras = request['extras'];
    return (
      request['query']?.toString() ?? '',
      extras is Map ? extras.cast<String, dynamic>() : const {},
    );
  }

  Future<bool> Function(AppAction action)? _onAction;

  /// Runs [action] for a menu the app fills itself.
  Future<bool> run(AppAction action) async =>
      await _onAction?.call(action) ?? false;

  /// Set by the download queue; answers whether there was a run to control.
  bool Function(DownloadControl control)? onDownloads;

  /// [onAction] answers whether it found something to do; [onPlay] plays
  /// what a spoken request names, or goes on playing when it names nothing,
  /// and answers whether it found music; [onSearch] looks for the words;
  /// [onContinue] goes on with a song another device played; [onOpen] plays
  /// or shows what a result of the system's search names by its id;
  /// [onPage] opens the page a system notification is about; [onNotice] takes
  /// a tapped notice Android drew itself, with the button if it was one.
  Future<void> initialize({
    required Future<bool> Function(AppAction action) onAction,
    required Future<bool> Function(String query, Map<String, dynamic> extras)
    onPlay,
    void Function(String query)? onSearch,
    Future<void> Function(String title, String artist, Duration position)?
    onContinue,
    Future<bool> Function(String id)? onOpen,
    Future<bool> Function(NotificationLink link)? onPage,
    void Function(String? link, String? button)? onNotice,
  }) async {
    _initialized = true;
    _onAction = onAction;
    _channel.setMethodCallHandler((call) async {
      try {
        switch (call.method) {
          case 'run':
            final action = AppAction.parse(call.arguments);
            return action != null && await onAction(action);
          case 'play':
            final (query, extras) = _spoken(call.arguments);
            return await onPlay(query, extras);
          case 'ask':
            return await _ask(call.arguments);
          case 'search':
            onSearch?.call(call.arguments?.toString() ?? '');
            return onSearch != null;
          case 'open':
            return await onOpen?.call('${call.arguments}') ?? false;
          case 'page':
            final page = NotificationPage.parse(call.arguments);
            if (page == null) return false;
            return await onPage?.call(NotificationLink(page)) ?? false;
          case 'notice':
            final notice = call.arguments;
            if (notice is! Map || onNotice == null) return false;
            onNotice(notice['link']?.toString(), notice['button']?.toString());
            return true;
          case 'continue':
            final song = call.arguments;
            if (song is! Map || onContinue == null) return false;
            await onContinue(
              '${song['title'] ?? ''}',
              '${song['artist'] ?? ''}',
              Duration(milliseconds: (song['position'] as num? ?? 0).toInt()),
            );
            return true;
          case 'downloads':
            final control = DownloadControl.parse(call.arguments);
            return control != null && (onDownloads?.call(control) ?? false);
          case 'cancelWork':
            return PlatformBridge.cancelBackgroundWork('${call.arguments}');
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
