import 'dart:io';
import 'dart:math' as math;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/services/pcm_analysis.dart';
import 'package:mornye/services/verified_download.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('SongPartsModel');

/// HTDemucs, the network that tells the parts of a song apart (MIT).
final PinnedFile songPartsModelFile = (
  url: Uri.parse(
    'https://huggingface.co/adefossez/HTDemucs/resolve/'
    'cbc8a9b1a87023b7fd74e7b3412e6321c0eab003/955717e8.safetensors',
  ),
  size: 84025440,
  checksum: 'd9fa14133cfcc034a6758923bb3a8ca9f8dfd0b582134643bbf83f72c17576dd',
);

/// The model on this device, there only after an explicit download.
class SongPartsModelStore {
  SongPartsModelStore({Future<Directory> Function()? root})
    : _root = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;
  late final Future<File> _file = _open();

  Future<File> _open() async {
    final folder = Directory('${(await _root()).path}/song_parts');
    await deletePartialDownloads(folder);
    return File('${folder.path}/htdemucs.safetensors');
  }

  /// Where the model is; null while it is not here.
  Future<String?> installed() async {
    final file = await _file;
    return await file.exists() ? file.path : null;
  }

  Future<void> download(
    http.Client client,
    void Function(int received) progress,
  ) async => downloadPinnedFile(
    songPartsModelFile,
    await _file,
    client,
    progress: progress,
  );

  Future<void> remove() async {
    final file = await _file;
    if (await file.exists()) await file.delete();
  }
}

/// Whether this device takes a song apart much faster than it plays. Only
/// then is the model offered.
class SongPartsBench {
  SongPartsBench({
    @visibleForTesting Future<double> Function()? guess,
    @visibleForTesting Future<int> Function()? memory,
  }) : _readMemory = memory ?? _memoryMiB {
    _guess = guess ?? _guessSpeed;
  }

  final Future<int> Function() _readMemory;
  late final Future<double> Function() _guess;

  static const _key = 'song_parts_speed_1';
  static const _triesKey = 'song_parts_tries_1';

  /// Seconds of a song in one second, as guessed before the download. The
  /// player needs power to spare: a phone slows down as it gets warm.
  static const _wanted = 2.5;

  /// The same with the model itself.
  static const _least = 1.7;

  /// Phones sold with 6 GB report a little less.
  static const _memory = 5200;

  /// A guess keeps the processor busy for a tenth of a second.
  static const _rounds = 3;
  static const _pause = Duration(milliseconds: 300);

  /// How often the app starts before a device counts as slow.
  static const _starts = 5;

  final _jobs = NativeAnalysisRequests();

  /// Remembered once it is certain. A busy moment says little about the
  /// device: the best of a few rounds counts, and a slow one is asked again
  /// the next time.
  Future<bool> fits() async {
    if (isAndroidTv) return false;
    try {
      if (await _readMemory() < _memory) return false;
      final prefs = await SharedPreferences.getInstance();
      final known = prefs.getDouble(_key);
      if (known != null) return known >= _wanted;
      var speed = 0.0;
      for (var round = 0; round < _rounds && speed < _wanted; round++) {
        if (round > 0) await Future<void>.delayed(_pause);
        speed = math.max(speed, await _guess());
      }
      final fast = speed >= _wanted;
      final tries = (prefs.getInt(_triesKey) ?? 0) + 1;
      if (fast || tries >= _starts) {
        await prefs.setDouble(_key, speed);
      } else {
        await prefs.setInt(_triesKey, tries);
      }
      return fast;
    } catch (error) {
      _log.w('Could not tell how fast this device is: $error');
      return false;
    }
  }

  /// Whether the [model] is fast enough here, now that it can be tried. The
  /// best of two: a busy moment says little about the device.
  Future<bool> passes(String model) async {
    for (var round = 0; round < 2; round++) {
      final speed = _speedOf(
        await _jobs.run('song-parts-speed', {
          'operation': 'measure_song_parts',
          'path': model,
        }),
      );
      if (speed >= _least) return true;
    }
    await (await SharedPreferences.getInstance()).setDouble(_key, 0);
    return false;
  }

  Future<double> _guessSpeed() async => _speedOf(
    await _jobs.run('song-parts-guess', {'operation': 'guess_song_parts'}),
  );

  static double _speedOf(Map<String, dynamic> answer) =>
      (answer['speed'] as num?)?.toDouble() ?? 0;

  static Future<int> _memoryMiB() async {
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) return (await info.androidInfo).physicalRamSize;
    if (Platform.isIOS) return (await info.iosInfo).physicalRamSize;
    if (Platform.isMacOS) return (await info.macOsInfo).memorySize >> 20;
    if (Platform.isWindows) {
      return (await info.windowsInfo).systemMemoryInMegabytes;
    }
    final total = RegExp(
      r'MemTotal:\s+(\d+) kB',
    ).firstMatch(await File('/proc/meminfo').readAsString());
    return int.parse(total?.group(1) ?? '0') >> 10;
  }
}
