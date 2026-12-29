import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/desktop_sleep.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';

import 'support/fixed_settings.dart';

class _Player extends Fake implements MusicPlayerController {
  int pauses = 0;

  @override
  Future<void> pauseHere() async => pauses++;
}

class _NoSong extends CurrentMediaItemNotifier {
  @override
  Stream<MediaItem?> build() => Stream.value(null);
}

class _Settings extends FixedSettingsNotifier {
  _Settings(super.initial);

  void show(AppSettings settings) => state = settings;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the setting', () {
    late StreamController<void> sleeps;
    late _Player player;
    late ProviderContainer container;
    late _Settings settings;

    Future<void> start(AppSettings initial, {bool played = true}) async {
      sleeps = StreamController<void>.broadcast(sync: true);
      player = _Player();
      settings = _Settings(initial);
      container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(() => settings),
          desktopSleepsProvider.overrideWithValue(sleeps.stream),
          musicPlayerControllerProvider.overrideWithValue(player),
          currentMediaItemProvider.overrideWith(_NoSong.new),
        ],
      );
      addTearDown(sleeps.close);
      addTearDown(container.dispose);
      if (played) container.listen(currentMediaItemProvider, (_, _) {});
      container.listen(desktopSleepPauseProvider, (_, _) {});
      await container.pump();
    }

    test('is off by default and remembered', () {
      expect(const AppSettings().pauseOnSleep, isFalse);
      expect(AppSettings.fromJson(const {}).pauseOnSleep, isFalse);
      final on = const AppSettings().copyWith(pauseOnSleep: true);
      expect(AppSettings.fromJson(on.toJson()).pauseOnSleep, isTrue);
      expect(on.copyWith(locale: 'id').pauseOnSleep, isTrue);
    });

    test('on, it pauses before each sleep', () async {
      await start(const AppSettings(pauseOnSleep: true));
      expect(player.pauses, 0);
      sleeps.add(null);
      sleeps.add(null);
      expect(player.pauses, 2);
    });

    test('off, it does not even follow the sleeps', () async {
      await start(const AppSettings());
      expect(sleeps.hasListener, isFalse);
    });

    test('a player that never started is not started to pause it', () async {
      await start(const AppSettings(pauseOnSleep: true), played: false);
      sleeps.add(null);
      expect(player.pauses, 0);
      expect(container.read(currentMediaItemProvider.exists), isFalse);
    });

    test('turned off while the app runs, it lets go', () async {
      await start(const AppSettings(pauseOnSleep: true));
      expect(sleeps.hasListener, isTrue);
      settings.show(const AppSettings());
      await container.pump();
      expect(sleeps.hasListener, isFalse);
    });
  });

  test('the window channel passes a sleep on', () async {
    debugDesktopPlatformOverride = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() {
      debugDesktopPlatformOverride = null;
      debugDefaultTargetPlatformOverride = null;
    });
    const channel = MethodChannel('com.zarz.mornye/window');
    addTearDown(() => channel.setMethodCallHandler(null));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    var sleeps = 0;
    final events = container
        .read(desktopSleepsProvider)
        .listen((_) => sleeps++);
    addTearDown(events.cancel);
    listenDesktopWindowFullScreen();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('systemSleep')),
          null,
        );
    expect(sleeps, 1);
  });

  test('Linux tells of a sleep, not of the waking', () async {
    final folder = await Directory.systemTemp.createTemp('bus');
    final server = DBusServer();
    addTearDown(() async {
      await server.close();
      await folder.delete(recursive: true);
    });
    final address = await server.listenAddress(DBusAddress.unix(dir: folder));
    // Only Linux and Windows know their user's id by themselves.
    DBusClient connect() =>
        DBusClient(address, authClient: DBusAuthClient(uid: '1000'));
    final login = connect();
    addTearDown(login.close);
    await login.requestName('org.freedesktop.login1');

    var sleeps = 0;
    late DBusClient bus;
    final stream = linuxSleeps(() => bus = connect());
    Future<void> announce(bool asleep) async {
      await login.emitSignal(
        path: DBusObjectPath('/org/freedesktop/login1'),
        interface: 'org.freedesktop.login1.Manager',
        name: 'PrepareForSleep',
        values: [DBusBoolean(asleep)],
      );
      // An answer to both means the signal before it has gone through.
      await login.ping('org.freedesktop.DBus');
      await bus.ping('org.freedesktop.DBus');
    }

    // Turned off and on again, it follows anew.
    for (var round = 1; round <= 2; round++) {
      final events = stream.listen((_) => sleeps++);
      await bus.ping('org.freedesktop.DBus');
      await announce(true);
      expect(sleeps, round);
      await announce(false);
      expect(sleeps, round);
      await events.cancel();
    }
  });
}
