import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('DesktopSleep');

/// Pauses this computer's own player before the computer sleeps or
/// hibernates, while the setting is on. It stays paused after waking.
final desktopSleepPauseProvider = Provider<void>((ref) {
  if (!ref.watch(settingsProvider.select((s) => s.pauseOnSleep))) return;
  final sleeps = ref.watch(desktopSleepsProvider).listen((_) {
    // Nothing has played yet, so there is no player to pause.
    if (!ref.read(currentMediaItemProvider.exists)) return;
    unawaited(ref.read(musicPlayerControllerProvider).pauseHere());
  });
  ref.onDispose(sleeps.cancel);
});

final _runner = StreamController<void>.broadcast(sync: true);

/// The window channel of Windows and macOS reports each sleep here.
void reportDesktopSleep() => _runner.add(null);

/// An event each time the computer is about to sleep.
final desktopSleepsProvider = Provider<Stream<void>>(
  (ref) => defaultTargetPlatform == TargetPlatform.linux
      ? linuxSleeps(DBusClient.system)
      : _runner.stream,
);

/// The sleeps systemd-logind announces. Without it the stream stays silent.
@visibleForTesting
Stream<void> linuxSleeps(DBusClient Function() connect) {
  DBusClient? client;
  StreamSubscription<DBusSignal>? signals;
  // ignore: close_sinks, it lives as long as the app
  late final StreamController<void> sleeps;
  sleeps = StreamController<void>.broadcast(
    onListen: () {
      final bus = client = connect();
      signals =
          DBusSignalStream(
            bus,
            sender: 'org.freedesktop.login1',
            path: DBusObjectPath('/org/freedesktop/login1'),
            interface: 'org.freedesktop.login1.Manager',
            name: 'PrepareForSleep',
            signature: DBusSignature('b'),
          ).listen((signal) {
            // It comes again with false after waking.
            if (signal.values.single.asBoolean()) sleeps.add(null);
          }, onError: (Object error) => _log.w('Cannot follow sleep: $error'));
    },
    onCancel: () async {
      try {
        await signals?.cancel();
      } finally {
        await client?.close();
      }
    },
  );
  return sleeps.stream;
}
