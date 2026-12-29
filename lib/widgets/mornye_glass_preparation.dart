import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassAccessibilityScope, LiquidGlassWidgets;
import 'package:mornye/controllers/mornye_glass_warmup.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';

/// Whether any Mornye glass here is a lens. The bar of a phone at the frosted
/// level is one too, and a flat one becomes it with Full Liquid Glass.
final mornyeDrawsLensProvider = Provider<bool>(
  (ref) => switch (ref.watch(mornyeGlassLevelProvider)) {
    MornyeGlassLevel.liquid => true,
    MornyeGlassLevel.frosted => usesMornyePhoneGlassSettings,
    MornyeGlassLevel.flat =>
      usesMornyePhoneGlassSettings &&
          ref.watch(themeProvider.select((s) => s.mornyeFullLiquidGlass)),
  },
);

/// Starts the one-time preparation when the full glass theme is enabled,
/// including switching to Mornye or enabling blur after the app has started.
class MornyeGlassPreparation extends ConsumerWidget {
  const MornyeGlassPreparation({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contrastBlocked = ref.watch(
      mornyeGlassContrastBlockedProvider(MediaQuery.highContrastOf(context)),
    );
    if (!MornyeGlassWarmup.isReady &&
        context.isMornye &&
        ref.watch(mornyeDrawsLensProvider) &&
        MornyeTheme.glassClarityOf(context) > 0.2 &&
        !contrastBlocked) {
      final view = View.maybeOf(context);
      if (view != null) unawaited(MornyeGlassWarmup.prepare(view));
    }
    // The glass package follows the app's theme rather than the system's,
    // and the app's own rule for when contrast turns glass off.
    return LiquidGlassWidgets.wrap(
      brightnessResolver: Theme.maybeBrightnessOf,
      child: GlassAccessibilityScope(
        reduceMotion: MornyeTheme.glassReduceMotionOf(context),
        reduceTransparency: contrastBlocked,
        child: child,
      ),
    );
  }
}
