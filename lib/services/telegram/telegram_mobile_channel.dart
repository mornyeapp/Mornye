import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:mornye/services/backend/backend_channel.dart';

/// Reaches the Telegram sync backend on Android through its own channels
/// (`TelegramHostPlugin.kt`), like Mornye Link does. The host takes the method
/// name and the arguments as JSON text and answers JSON text.
///
/// A build whose host has no such plugin answers [MissingPluginException].
class TelegramMobileChannel extends BackendChannel {
  TelegramMobileChannel({MethodChannel? methods, EventChannel? events})
    : _methods = methods ?? const MethodChannel('com.zarz.mornye/telegram'),
      _events = events ?? const EventChannel('com.zarz.mornye/telegram/events');

  static final shared = TelegramMobileChannel();

  final MethodChannel _methods;
  final EventChannel _events;

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    final reply = await _methods.invokeMethod<String>(
      method,
      jsonEncode(arguments ?? const <String, Object?>{}),
    );
    if (reply == null || reply.isEmpty) return null;
    return jsonDecode(reply) as T?;
  }

  /// The `arguments` of each `telegramEvent` the host pushes.
  Stream<Object?> telegramEvents() =>
      _events.receiveBroadcastStream().map((raw) {
        if (raw is! String) return null;
        final event = jsonDecode(raw);
        return event is Map && event['method'] == 'telegramEvent'
            ? event['arguments']
            : null;
      });

  @override
  void setMethodCallHandler(BackendCallHandler? handler) {}

  @override
  Stream<dynamic> downloadProgressEvents() => const Stream.empty();

  @override
  Stream<dynamic> libraryScanProgressEvents() => const Stream.empty();
}
