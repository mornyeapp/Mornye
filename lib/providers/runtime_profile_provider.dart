import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// True on low-end hardware (arm32-only, low-RAM or an Android phone on the
/// low motion tier), resolved at startup in main.dart via a ProviderScope
/// override. UI uses it to skip expensive effects like the shell's backdrop
/// blur.
final lowEndDeviceProvider = Provider<bool>((ref) => false);

/// Hardware ceiling for Material decorations. A preference for glass or a
/// particular animation speed must not change the hardware profile.
final materialMotionTierProvider = Provider<MaterialMotionTier>(
  (ref) => ref.watch(lowEndDeviceProvider)
      ? MaterialMotionTier.low
      : MaterialMotionTier.flagship,
);

/// The budget the listener chose for an area, or null to follow the device.
/// A television has no such choice.
final chosenMotionTierProvider =
    Provider.family<MaterialMotionTier?, MotionArea>((ref, area) {
      if (isAndroidTv) return null;
      final choice = ref.watch(
        settingsProvider.select((s) => s.animationChoice),
      );
      return switch (choice) {
        AnimationChoice.automatic => null,
        AnimationChoice.all => MaterialMotionTier.flagship,
        AnimationChoice.custom =>
          ref.watch(
                settingsProvider.select((s) => s.animationsOff.contains(area)),
              )
              ? MaterialMotionTier.low
              : MaterialMotionTier.flagship,
      };
    });

/// Whether an area leaves out the motion that slow devices save, in either
/// style. Costly surfaces such as glass keep to [lowEndDeviceProvider].
final calmAnimationsProvider = Provider.family<bool, MotionArea>(
  (ref, area) => switch (ref.watch(chosenMotionTierProvider(area))) {
    null => ref.watch(lowEndDeviceProvider),
    final tier => tier == MaterialMotionTier.low,
  },
);

/// Raw device capability decided by the startup runtime profile (overridden
/// in main.dart). Much memory and a chip that is not slow enable blur.
final deviceSupportsBackdropBlurProvider = Provider<bool>((ref) => false);

/// Startup capability for the app-wide liquid material and continuously
/// filtered artwork and lyrics. The phone bar can choose its own glass level.
final deviceSupportsLiquidGlassProvider = Provider<bool>((ref) => true);

/// Whether backdrop blur effects should render: the device default, or the
/// user's manual override from appearance settings.
final backdropBlurEnabledProvider = Provider<bool>((ref) {
  return ref.watch(deviceSupportsBackdropBlurProvider) ||
      ref.watch(settingsProvider.select((s) => s.forceBackdropBlur));
});

/// Flutter also reports Android's medium contrast as high contrast. Respect
/// that request unless the user explicitly forces glass; this only controls
/// decorative surfaces, never the inherited text or reduced-motion settings.
final mornyeGlassContrastBlockedProvider = Provider.family<bool, bool>(
  (ref, highContrast) =>
      highContrast &&
      !ref.watch(settingsProvider.select((s) => s.forceBackdropBlur)),
);

/// How much of Mornye's glass the device renders.
enum MornyeGlassLevel {
  /// Opaque surfaces; no backdrop sampling.
  flat,

  /// Translucent surfaces over one backdrop blur; no shader passes.
  frosted,

  /// Impeller backdrop refraction, with a blur fallback on other renderers.
  liquid,
}

final mornyeGlassLevelProvider = Provider<MornyeGlassLevel>((ref) {
  final lowEnd = ref.watch(lowEndDeviceProvider);
  if (!lowEnd && ref.watch(deviceSupportsLiquidGlassProvider)) {
    return MornyeGlassLevel.liquid;
  }
  // The user's "always use blur effects" override restores the full material.
  if (ref.watch(backdropBlurEnabledProvider)) return MornyeGlassLevel.liquid;
  return lowEnd ? MornyeGlassLevel.flat : MornyeGlassLevel.frosted;
});

bool get usesMornyePhoneGlassSettings =>
    !isDesktopPlatform &&
    !isAndroidTv &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Backdrop blur for Mornye surfaces (frosted or liquid).
final mornyeBlurEnabledProvider = Provider<bool>(
  (ref) => ref.watch(mornyeGlassLevelProvider) != MornyeGlassLevel.flat,
);

/// Higher-quality glass and continuously filtered artwork / lyric effects.
final mornyeLiquidGlassProvider = Provider<bool>(
  (ref) => ref.watch(mornyeGlassLevelProvider) == MornyeGlassLevel.liquid,
);
