import 'dart:async';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';
import 'package:integration_test/common.dart';

/// Requires a dedicated, unlocked emulator with local network access.
/// Set ANDROID_SERIAL and MORNYE_TEST_AVD to its serial and AVD name.
Future<void> main() async {
  final env = Platform.environment;
  final serial = env['ANDROID_SERIAL'] ?? '';
  final avd = env['MORNYE_TEST_AVD'] ?? '';
  final package = env['MORNYE_TEST_PACKAGE'] ?? 'com.zarz.mornye';
  Future<String> adb(List<String> arguments) async {
    final result = await Process.run(env['ADB_PATH'] ?? 'adb', [
      '-s',
      serial,
      ...arguments,
    ]).timeout(const Duration(seconds: 10));
    if (result.exitCode != 0) throw StateError('adb failed: ${result.stderr}');
    return (result.stdout as String).trim();
  }

  if (!serial.startsWith('emulator-') ||
      avd.isEmpty ||
      (await adb(['emu', 'avd', 'name'])).split('\n').first.trim() != avd) {
    throw StateError('Select a dedicated Android emulator for this test');
  }
  final driver = await FlutterDriver.connect();
  Future<String> shell(List<String> args) => adb(['shell', ...args]);
  Future<void> key(String code) => shell(['input', 'keyevent', code]);
  Future<void> showApp() async {
    await key('KEYCODE_WAKEUP');
    await shell(['wm', 'dismiss-keyguard']);
    // Not a launcher entry: the test changes the icon.
    await shell([
      'am',
      'start',
      '-n',
      '$package/com.zarz.mornye.MornyeActivity',
    ]);
  }

  Future<bool> sharing() async => (await shell([
    'dumpsys',
    'activity',
    'services',
    '$package/com.zarz.mornye.LinkConnectionService',
  ])).contains('isForeground=true');
  // dumpsys also includes a history of already released locks.
  bool locked(String power) =>
      RegExp(r'PARTIAL_WAKE_LOCK.*Mornye:LinkHost').hasMatch(power);
  final pid = await shell(['pidof', '-s', package]);
  Future<void> marker(String name) async {
    final timer = Stopwatch()..start();
    while (timer.elapsed < const Duration(seconds: 36)) {
      final logs = await adb(['logcat', '-d', '--pid=$pid', '-s', 'flutter:I']);
      if (logs.contains('LinkBackgroundTest $name')) return;
      await Future<void>.delayed(const Duration(milliseconds: 450));
    }
    throw TimeoutException('Missing LinkBackgroundTest $name');
  }

  try {
    final result = driver.requestData(
      null,
      timeout: const Duration(minutes: 3),
    );
    final checks = <String>[];
    try {
      for (final step in ['home', 'sleep']) {
        await marker('ready $step');
        if (locked(await shell(['dumpsys', 'power']))) {
          checks.add('$step foreground CPU lock');
        }
        await key(step == 'home' ? 'KEYCODE_HOME' : 'KEYCODE_SLEEP');
        await Future<void>.delayed(const Duration(seconds: 3));
        final power = await shell(['dumpsys', 'power']);
        final asleep = RegExp(r'mWakefulness=(Asleep|Dozing)').hasMatch(power);
        final foreground = await sharing();
        final awake = locked(power);
        stdout.writeln('$step asleep=$asleep service=$foreground cpu=$awake');
        if (asleep != (step == 'sleep')) checks.add('$step screen');
        if (!foreground || !awake) checks.add('$step service');
        await marker('passed $step');
        await showApp();
      }
      await marker('client only');
      if (!await sharing()) checks.add('host stop interrupted the client');
    } on TimeoutException catch (error) {
      checks.add(error.message ?? 'test step');
      await showApp();
    }
    final response = Response.fromJson(await result);
    if (!response.allTestsPassed) {
      throw StateError(response.formattedFailureDetails);
    }
    if (await sharing()) checks.add('service still running after stop');
    if (locked(await shell(['dumpsys', 'power']))) {
      checks.add('wake lock left behind');
    }
    if (checks.isNotEmpty) throw StateError(checks.join(', '));
    stdout.writeln('Link kept the same connection through Home and sleep.');
  } finally {
    await driver.close();
  }
}
