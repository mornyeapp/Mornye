import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preserve the image cache and glass defaults independently of how much
/// decorative motion the display can afford.
enum _MemoryTier {
  // The bytes are the limit. A row's cover takes 36 KiB, so a low count
  // would forget the player's cover after a short scroll.
  low(500, 24),
  standard(800, 60),
  high(1000, 80);

  const _MemoryTier(this.images, this.mebibytes);

  final int images;
  final int mebibytes;
}

@immutable
class RuntimeProfile {
  const RuntimeProfile._(
    this._memory,
    this.motion, {
    this.enableBackdropBlur = false,
    bool stable = true,
  }) : _stable = stable;

  final _MemoryTier _memory;
  final bool _stable;
  final MaterialMotionTier motion;

  /// Blur without being asked for: much memory and a chip that is not slow.
  final bool enableBackdropBlur;

  int get imageCacheMaximumSize => _memory.images;
  int get imageCacheMaximumSizeBytes => _memory.mebibytes << 20;
  bool get disableOverscrollEffects => _memory == _MemoryTier.low;

  /// Whether the Mornye style leaves its costly effects out too. Only
  /// Android: an iPhone with 3 GB still draws its glass.
  bool get lowEnd =>
      _memory == _MemoryTier.low ||
      defaultTargetPlatform == TargetPlatform.android &&
          motion == MaterialMotionTier.low;

  factory RuntimeProfile.android({
    required bool arm32Only,
    required bool lowRam,
    required int ramMiB,
    required int processors,
    required int sdk,
    PhoneChip chip = PhoneChip.ordinary,
    bool memoryPressure = false,
  }) {
    final limited = arm32Only || lowRam || ramMiB <= 2500;
    final lowEnd = limited || memoryPressure;
    final memory = lowEnd
        ? _MemoryTier.low
        : ramMiB >= 6000
        ? _MemoryTier.high
        : _MemoryTier.standard;
    final motion = MaterialMotionTier.android(
      lowEnd: lowEnd,
      ramMiB: ramMiB,
      processors: processors,
      sdk: sdk,
      chip: chip,
    );
    return RuntimeProfile._(
      memory,
      motion,
      enableBackdropBlur:
          memory == _MemoryTier.high &&
          chip != PhoneChip.slow &&
          motion != MaterialMotionTier.low,
      stable: ramMiB > 0 && (limited || !memoryPressure),
    );
  }

  static Future<RuntimeProfile> _mobile() async {
    final processors = Platform.numberOfProcessors;
    if (Platform.isIOS) {
      final info = await DeviceInfoPlugin().iosInfo;
      return RuntimeProfile._(
        _MemoryTier.standard,
        MaterialMotionTier.ios(
          ramMiB: info.physicalRamSize,
          processors: processors,
        ),
      );
    }
    final (info, chip) = await (
      DeviceInfoPlugin().androidInfo,
      _readChip(processors),
    ).wait;
    return RuntimeProfile.android(
      arm32Only: info.supported64BitAbis.isEmpty,
      lowRam: info.systemFeatures.contains('android.hardware.ram.low'),
      // device_info_plus 13.3 reports MemoryInfo.lowMemory here. Keep
      // this launch light without persisting a temporary shortage.
      memoryPressure: info.isLowRamDevice,
      ramMiB: info.physicalRamSize,
      processors: processors,
      sdk: info.version.sdkInt,
      chip: chip,
    );
  }

  static Future<PhoneChip> _readChip(int processors) async {
    Future<String?> read(String path) async {
      try {
        return await File(path).readAsString();
      } on FileSystemException {
        return null;
      }
    }

    // A sleeping core is not in [processors], so ask for eight at least.
    final cores = [
      for (var core = 0; core < math.max(8, processors); core++)
        read('/sys/devices/system/cpu/cpu$core/cpufreq/cpuinfo_max_freq'),
    ];
    final features = modernCores(await read('/proc/cpuinfo'));
    return PhoneChip.of([
      for (final speed in await Future.wait(cores))
        int.tryParse(speed?.trim() ?? ''),
    ], modern: features);
  }

  /// Whether `/proc/cpuinfo` names an instruction of ARMv8.2, or null where
  /// it does not list any 64-bit ones.
  @visibleForTesting
  static bool? modernCores(String? cpuInfo) {
    final line = RegExp(r'^Features\s*:(.*)$', multiLine: true);
    final features = line.firstMatch(cpuInfo ?? '')?[1]?.trim().split(' ');
    if (features == null || !features.contains('asimd')) return null;
    return features.contains('atomics') || features.contains('asimdhp');
  }

  // Older installations kept only the memory tier. Never interpret that
  // as a measured capability for animation. v2 did not know the chip.
  static const _legacyKey = 'runtime_profile_tier_v1';
  static const _oldKeys = [_legacyKey, 'runtime_profile_tier_v2'];
  static const _key = 'runtime_profile_tier_v3';

  static Future<void> clearForRestore(SharedPreferences prefs) async {
    for (final key in [_key, ..._oldKeys]) {
      await prefs.remove(key);
    }
  }

  Future<void> _cache(SharedPreferences prefs) async {
    try {
      await prefs.setStringList(_key, [
        _memory.name,
        motion.name,
        enableBackdropBlur ? 'blur' : 'plain',
      ]);
      for (final key in _oldKeys) {
        await prefs.remove(key);
      }
    } catch (error) {
      debugPrint('Could not cache the runtime profile (${error.runtimeType})');
    }
  }

  static Future<RuntimeProfile> load(SharedPreferences prefs) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return RuntimeProfile._(
        _MemoryTier.standard,
        MaterialMotionTier.desktop(Platform.numberOfProcessors),
      );
    }
    // Only Android checks an installation marker before reading this cache.
    // An iOS backup may carry preferences to a different device.
    return loadMobile(Platform.isAndroid ? prefs : null, detect: _mobile);
  }

  /// A slow read must not delay launch for long or change a transition
  /// already running. With an installation-local cache it can help the next
  /// launch. Only a launch without one waits, so that it looks like the next.
  @visibleForTesting
  static Future<RuntimeProfile> loadMobile(
    SharedPreferences? prefs, {
    required Future<RuntimeProfile> Function() detect,
  }) async {
    if (prefs?.get(_key) case [String tier, String name, String blur]) {
      final memory = _MemoryTier.values.asNameMap()[tier];
      final motion = MaterialMotionTier.values.asNameMap()[name];
      if (memory != null &&
          motion != null &&
          (memory != _MemoryTier.low || motion == MaterialMotionTier.low)) {
        return RuntimeProfile._(
          memory,
          motion,
          enableBackdropBlur: blur == 'blur',
        );
      }
    }
    final legacy = _MemoryTier.values.asNameMap()[prefs?.get(_legacyKey)];
    final fallback = RuntimeProfile._(
      legacy ?? _MemoryTier.standard,
      legacy == _MemoryTier.low
          ? MaterialMotionTier.low
          : MaterialMotionTier.mid,
    );
    try {
      final reading = detect().then((profile) {
        if (prefs != null && profile._stable) unawaited(profile._cache(prefs));
        return profile;
      });
      return await reading.timeout(
        const Duration(milliseconds: 400),
        onTimeout: () => fallback,
      );
    } catch (error) {
      debugPrint('Could not read the runtime profile (${error.runtimeType})');
      return fallback;
    }
  }
}
