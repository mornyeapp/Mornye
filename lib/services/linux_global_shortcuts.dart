import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The portal owns the actual binding on Wayland. Its trigger description
/// takes precedence over the suggestion captured in the app.
class LinuxGlobalShortcuts {
  static const _bus = 'org.freedesktop.portal.Desktop';
  static const _interface = 'org.freedesktop.portal.GlobalShortcuts';
  static final _path = DBusObjectPath('/org/freedesktop/portal/desktop');

  static bool get usePortal =>
      defaultTargetPlatform == TargetPlatform.linux &&
      Platform.isLinux &&
      (Platform.environment['WAYLAND_DISPLAY']?.isNotEmpty ?? false) &&
      Platform.environment['GDK_BACKEND'] != 'x11';

  final _client = DBusClient.session();
  StreamSubscription<DBusSignal>? _events;
  StreamSubscription<DBusSignal>? _closed;

  static String? trigger(SingleActivator key) {
    final label = key.trigger.keyLabel;
    final symbol = switch (key.trigger) {
      LogicalKeyboardKey.arrowLeft => 'Left',
      LogicalKeyboardKey.arrowRight => 'Right',
      LogicalKeyboardKey.arrowDown => 'Down',
      LogicalKeyboardKey.arrowUp => 'Up',
      LogicalKeyboardKey.enter => 'Return',
      LogicalKeyboardKey.space => 'space',
      LogicalKeyboardKey.comma => 'comma',
      LogicalKeyboardKey.period => 'period',
      LogicalKeyboardKey.minus => 'minus',
      LogicalKeyboardKey.equal => 'equal',
      _ =>
        RegExp(r'^[a-zA-Z0-9]$').hasMatch(label)
            ? label.toLowerCase()
            : RegExp(r'^F[0-9]{1,2}$').hasMatch(label)
            ? label
            : null,
    };
    if (symbol == null) return null;
    return [
      if (key.control) 'CTRL',
      if (key.alt) 'ALT',
      if (key.shift) 'SHIFT',
      if (key.meta) 'LOGO',
      symbol,
    ].join('+');
  }

  Future<Map<String, DBusValue>> _request(
    String name,
    List<DBusValue> args,
  ) async {
    // Subscribe before the method call. A cached grant can arrive before
    // callMethod completes. Match the portal's returned request path.
    final handle = Completer<DBusObjectPath>();
    final result = Completer<DBusSignal?>();
    final subscription =
        DBusSignalStream(
          _client,
          sender: _bus,
          interface: 'org.freedesktop.portal.Request',
          name: 'Response',
          signature: DBusSignature('ua{sv}'),
        ).listen(
          (event) async {
            if (event.path == await handle.future && !result.isCompleted) {
              result.complete(event);
            }
          },
          onError: (Object error) {
            if (!result.isCompleted) result.complete(null);
          },
        );
    try {
      final response = await _client
          .callMethod(
            destination: _bus,
            path: _path,
            interface: _interface,
            name: name,
            values: args,
            replySignature: DBusSignature('o'),
          )
          .timeout(const Duration(seconds: 10));
      handle.complete(response.returnValues.single.asObjectPath());
      final responseSignal = await result.future.timeout(
        const Duration(minutes: 2),
      );
      if (responseSignal == null ||
          responseSignal.values.first.asUint32() != 0) {
        throw StateError('Portal declined shortcut');
      }
      return responseSignal.values.last.asStringVariantDict();
    } finally {
      if (!handle.isCompleted) handle.complete(_path);
      await subscription.cancel();
    }
  }

  Map<String, String> _descriptions(DBusValue shortcuts) => {
    for (final item in shortcuts.asArray())
      item.asStruct().first.asString():
          item
              .asStruct()
              .last
              .asStringVariantDict()['trigger_description']
              ?.asString() ??
          '',
  };

  Future<Map<String, String>> bind(
    Map<String, SingleActivator> keys,
    void Function(String) pressed,
    void Function(Map<String, String>) changed,
  ) async {
    // Establish the session bus before subscribing. If it isn't available,
    // fail this edit without leaving a pending signal subscription.
    await _client.getId().timeout(const Duration(seconds: 5));
    final session = await _request('CreateSession', [
      DBusDict.stringVariant({
        'session_handle_token': DBusString(
          'mornye${DateTime.now().microsecondsSinceEpoch}',
        ),
      }),
    ]);
    final path = DBusObjectPath(session['session_handle']!.asString());
    _events =
        DBusSignalStream(
          _client,
          sender: _bus,
          path: _path,
          interface: _interface,
        ).listen((event) {
          if (event.values.length < 2 || event.values.first != path) return;
          if (event.name == 'Activated') pressed(event.values[1].asString());
          if (event.name == 'ShortcutsChanged') {
            changed(_descriptions(event.values[1]));
          }
        }, onError: (Object error) => changed({}));
    _closed = DBusSignalStream(
      _client,
      sender: _bus,
      path: path,
      interface: 'org.freedesktop.portal.Session',
      name: 'Closed',
    ).listen((_) => changed({}), onError: (Object error) => changed({}));
    final result = await _request('BindShortcuts', [
      path,
      DBusArray(DBusSignature('(sa{sv})'), [
        for (final entry in keys.entries)
          DBusStruct([
            DBusString(entry.key),
            DBusDict.stringVariant({
              'description': DBusString(
                entry.key
                    .replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]}')
                    .toLowerCase(),
              ),
              if (trigger(entry.value) case final suggestion?)
                'preferred_trigger': DBusString(suggestion),
            }),
          ]),
      ]),
      const DBusString(''),
      DBusDict.stringVariant({}),
    ]);
    return _descriptions(result['shortcuts']!);
  }

  Future<void> close() async {
    try {
      await _events?.cancel();
      await _closed?.cancel();
      // The session belongs to this dedicated connection.
    } finally {
      await _client.close();
    }
  }
}
