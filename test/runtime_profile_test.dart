import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/runtime_profile.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:shared_preferences/shared_preferences.dart';

RuntimeProfile _device({
  int ram = 12000,
  int processors = 8,
  bool arm32Only = false,
  bool lowRam = false,
  bool memoryPressure = false,
}) => RuntimeProfile.android(
  arm32Only: arm32Only,
  lowRam: lowRam,
  memoryPressure: memoryPressure,
  ramMiB: ram,
  processors: processors,
  sdk: 34,
);

Future<SharedPreferences> _preferences(Map<String, Object> values) {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  test('animation limits preserve the existing cache and glass budgets', () {
    for (final device in [
      _device(arm32Only: true),
      _device(lowRam: true),
      _device(ram: 2500),
    ]) {
      expect(device.motion, MaterialMotionTier.low);
      expect(device.imageCacheMaximumSize, 500);
      expect(device.imageCacheMaximumSizeBytes, 24 << 20);
      expect(device.disableOverscrollEffects, isTrue);
      expect(device.enableBackdropBlur, isFalse);
    }
    final small = _device(ram: 3000);
    expect(small.motion, MaterialMotionTier.low);
    expect(small.imageCacheMaximumSizeBytes, 60 << 20);
    expect(small.disableOverscrollEffects, isFalse);
    final standard = _device(ram: 5600);
    expect(standard.motion, MaterialMotionTier.mid);
    expect(standard.imageCacheMaximumSize, 800);
    expect(standard.enableBackdropBlur, isFalse);
    final quad = _device(processors: 4);
    expect(quad.motion, MaterialMotionTier.low);
    expect(quad.enableBackdropBlur, isTrue);
    expect(quad.imageCacheMaximumSize, 1000);
    expect(quad.imageCacheMaximumSizeBytes, 80 << 20);
  });

  test(
    'upgrade probes once and a restored installation probes again',
    () async {
      final prefs = await _preferences({'runtime_profile_tier_v1': 'high'});
      var reads = 0;
      Future<RuntimeProfile> load() => RuntimeProfile.loadMobile(
        prefs,
        detect: () async {
          reads++;
          return _device(ram: reads == 1 ? 7750 : 3000);
        },
      );
      expect((await load()).motion, MaterialMotionTier.high);
      await prefs.reload();
      final next = await load();
      expect(next.motion, MaterialMotionTier.high);
      expect(next.enableBackdropBlur, isTrue);
      expect(reads, 1);
      await RuntimeProfile.clearForRestore(prefs);
      expect(prefs.getKeys(), isEmpty);
      expect((await load()).motion, MaterialMotionTier.low);
      expect(reads, 2);
    },
  );

  test(
    'without an installation marker each launch reads its own device',
    () async {
      var reads = 0;
      Future<RuntimeProfile> launch() => RuntimeProfile.loadMobile(
        null,
        detect: () async => _device(ram: ++reads == 1 ? 12000 : 3000),
      );
      expect((await launch()).motion, MaterialMotionTier.flagship);
      expect((await launch()).motion, MaterialMotionTier.low);
      expect(reads, 2);
      final failed = await RuntimeProfile.loadMobile(
        null,
        detect: () => throw StateError('not ready'),
      );
      expect(failed.motion, MaterialMotionTier.mid);
    },
  );

  test('temporary memory pressure limits only the current launch', () async {
    final prefs = await _preferences({});
    Future<RuntimeProfile> launch(RuntimeProfile profile) =>
        RuntimeProfile.loadMobile(prefs, detect: () async => profile);
    final busy = await launch(_device(memoryPressure: true));
    expect(busy.motion, MaterialMotionTier.low);
    expect(busy.imageCacheMaximumSizeBytes, 24 << 20);
    expect(prefs.getKeys(), isEmpty);
    expect((await launch(_device(ram: 0))).motion, MaterialMotionTier.low);
    expect(prefs.getKeys(), isEmpty);
    expect((await launch(_device())).motion, MaterialMotionTier.flagship);
    await RuntimeProfile.clearForRestore(prefs);
    // A low RAM system feature is stable, including under memory pressure.
    await launch(_device(lowRam: true, memoryPressure: true));
    expect((await launch(_device())).motion, MaterialMotionTier.low);
  });

  test('failed hardware reads do not make a fallback permanent', () async {
    final prefs = await _preferences({
      'runtime_profile_tier_v1': 'low',
      'runtime_profile_tier_v2': ['low', 'flagship'],
    });
    final first = await RuntimeProfile.loadMobile(
      prefs,
      detect: () => throw StateError('not ready'),
    );
    expect(first.motion, MaterialMotionTier.low);
    expect(first.disableOverscrollEffects, isTrue);
    final next = await RuntimeProfile.loadMobile(
      prefs,
      detect: () async => _device(),
    );
    expect(next.motion, MaterialMotionTier.flagship);
    expect(next.enableBackdropBlur, isTrue);
  });

  test(
    'a slow probe cannot delay launch or change a live transition',
    () async {
      final prefs = await _preferences({'runtime_profile_tier_v2': 'obsolete'});
      fakeAsync((time) {
        final pending = Completer<RuntimeProfile>();
        RuntimeProfile? first;
        RuntimeProfile? next;
        var reads = 0;
        Future<RuntimeProfile> load() => RuntimeProfile.loadMobile(
          prefs,
          detect: () {
            reads++;
            return pending.future;
          },
        );
        load().then((value) => first = value);
        time.elapse(const Duration(milliseconds: 99));
        expect(first, isNull);
        time.elapse(const Duration(milliseconds: 1));
        expect(first?.motion, MaterialMotionTier.mid);
        expect(first?.enableBackdropBlur, isFalse);
        pending.complete(_device());
        time.flushMicrotasks();
        load().then((value) => next = value);
        time.flushMicrotasks();
        expect(next?.motion, MaterialMotionTier.flagship);
        expect(first?.motion, MaterialMotionTier.mid);
        expect(reads, 1);
        expect(time.nonPeriodicTimerCount, 0);
      });
    },
  );
}
