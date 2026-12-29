import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopScopeCapsule;
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/mornye_selection_pill.dart';
import 'package:mornye/widgets/mornye_liquid_backdrop.dart';
import 'package:mornye/widgets/mornye_motion_glass.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';
import 'package:mornye/widgets/nav_destination_icons.dart';
import 'package:mornye/widgets/settings_form.dart';

class MornyeSegmentedControl extends ConsumerWidget {
  const MornyeSegmentedControl({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.samplesBackdrop = true,
    this.compact = false,
    this.shrinksLabels = false,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  /// See [MornyeGlass.samplesBackdrop].
  final bool samplesBackdrop;

  /// A pointer-sized control for a desktop toolbar, 36 tall.
  final bool compact;

  /// Makes labels wider than their segment smaller instead of cutting them.
  final bool shrinksLabels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A computer's Settings takes the small segmented control as well.
    if (MornyeSettingsForm.of(context) ||
        MornyeSettingsTheme.desktopList(context)) {
      return SettingsFormSegments(
        labels: labels,
        selectedIndex: selectedIndex,
        onChanged: onChanged,
      );
    }
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    // At least 56 so each segment keeps a 48 dp target inside the pill inset.
    final height = compact
        ? scaler.scale(36)
        : (scaler.scale(15) + 36).clamp(56.0, double.infinity);
    final contrastBlocked = ref.watch(
      mornyeGlassContrastBlockedProvider(MediaQuery.highContrastOf(context)),
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 0 : 8),
      child: SizedBox(
        height: height,
        child: MornyeGlassPress(
          radius: height / 2,
          child: MornyeGlass.navigation(
            blurEnabled: ref.watch(mornyeBlurEnabledProvider),
            radius: height / 2,
            samplesBackdrop: samplesBackdrop,
            child: MornyeSelectionPill(
              contrastBlocked: contrastBlocked,
              // The held lens follows a finger. A click never holds it, and
              // over an opaque toolbar it only refracts a flat fill, so desktop
              // skips it.
              liquidInteraction:
                  !isDesktopPlatform &&
                  ref.watch(mornyeLiquidGlassProvider) &&
                  MornyeTheme.glassClarityOf(context) > 0.2,
              labels: labels,
              selectedIndex: selectedIndex,
              onChanged: onChanged,
              padding: EdgeInsets.all(compact ? 3 : 4),
              itemBuilder: (context, index, selected) {
                final label = Text(
                  labels[index],
                  maxLines: 1,
                  overflow: shrinksLabels ? null : TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                );
                if (!shrinksLabels) return Center(child: label);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: FittedBox(fit: BoxFit.scaleDown, child: label),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared material for panels, menus, dialogs and floating sheets.
class MornyeGlassPanel extends ConsumerWidget {
  const MornyeGlassPanel({
    super.key,
    required this.child,
    this.radius = 32,
    this.firstInGroup = true,
    this.lastInGroup = true,
    this.strongTint = false,
    this.tintOpacity,
    this.tintColor,
    this.blurEnabled = true,
    this.samplesBackdrop = true,
    this.refracts = true,
    this.highlightBorder = false,
    this.smoothCorners = false,
    this.highlightIntensity = 1,
    this.glassProgress = 1,
  });

  const MornyeGlassPanel.overlay({
    super.key,
    required this.child,
    this.radius = 32,
    this.firstInGroup = true,
    this.lastInGroup = true,
    this.tintOpacity = 0.78,
    this.tintColor,
    this.blurEnabled = true,
    this.samplesBackdrop = true,
    this.refracts = true,
    this.highlightBorder = false,
    this.smoothCorners = false,
    this.highlightIntensity = 1,
    this.glassProgress = 1,
  }) : strongTint = true;

  /// A computer's panel: tinted nearly solid and without the lens, which
  /// lets the page through whatever its tint, so its text reads over a
  /// colorful page.
  const MornyeGlassPanel.desktopPanel({
    super.key,
    required this.child,
    this.radius = 28,
  }) : firstInGroup = true,
       lastInGroup = true,
       strongTint = true,
       tintOpacity = desktopPanelTint,
       tintColor = null,
       blurEnabled = true,
       samplesBackdrop = true,
       refracts = false,
       highlightBorder = false,
       smoothCorners = false,
       highlightIntensity = 1,
       glassProgress = 1;

  /// The [tintOpacity] of a computer's panel.
  static const double desktopPanelTint = 1;

  final Widget child;
  final double radius;
  final bool firstInGroup;
  final bool lastInGroup;
  final bool strongTint;
  final double? tintOpacity;
  final Color? tintColor;
  final bool blurEnabled;

  /// See [MornyeGlass.samplesBackdrop].
  final bool samplesBackdrop;

  /// See [MornyeGlass.refracts].
  final bool refracts;
  final bool highlightBorder;
  final bool smoothCorners;
  final double highlightIntensity;
  final double glassProgress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MornyeGlass.navigation(
      refracts: refracts,
      radius: radius,
      firstInGroup: firstInGroup,
      lastInGroup: lastInGroup,
      strongTint: strongTint,
      tintOpacity: tintOpacity,
      tintColor: tintColor,
      blurEnabled: blurEnabled && ref.watch(mornyeBlurEnabledProvider),
      samplesBackdrop: samplesBackdrop,
      highlightBorder: highlightBorder,
      smoothCorners: smoothCorners,
      highlightIntensity: highlightIntensity,
      glassProgress: glassProgress,
      // Tile ink must paint above the glass tint rather than beneath it.
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// Keeps glass controls mounted while Android chrome chooses its backdrop.
class MornyeMovingGlass extends InheritedWidget {
  const MornyeMovingGlass({
    required this.moving,
    this.alwaysAdaptiveBlur = false,
    this.glassLevel,
    required super.child,
    super.key,
  });

  final bool moving;
  final bool alwaysAdaptiveBlur;

  /// An explicit level supplies the blur policy for the phone bar.
  final MornyeGlassLevel? glassLevel;

  static MornyeMovingGlass? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MornyeMovingGlass>();

  @override
  bool updateShouldNotify(MornyeMovingGlass oldWidget) =>
      moving != oldWidget.moving ||
      alwaysAdaptiveBlur != oldWidget.alwaysAdaptiveBlur ||
      glassLevel != oldWidget.glassLevel;
}

/// Bounded glass: Impeller lenses refract a blurred backdrop, while frosted
/// surfaces share ordinary blur passes. Foreground content stays above glass.
class MornyeGlass extends ConsumerWidget {
  const MornyeGlass.navigation({
    super.key,
    required this.child,
    required this.blurEnabled,
    this.radius = 32,
    this.firstInGroup = true,
    this.lastInGroup = true,
    this.strongTint = false,
    this.tintOpacity,
    this.tintColor,
    this.samplesBackdrop = true,
    this.refracts = true,
    this.highlightBorder = false,
    this.refractionDepth = 0.30,
    this.smoothCorners = false,
    this.highlightIntensity = 1,
    this.glassProgress = 1,
  });

  // Quantized and shared across surfaces. Avoid composed color filters and
  // rebuilding a Gaussian filter for each clarity-slider animation frame.
  static const _blurSigmas = [2.0, 3.0, 6.0, 16.0];
  static final _blurs = [
    for (final sigma in _blurSigmas)
      ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
  ];

  // The lens softens the backdrop with its frost; this blur adds to it as the
  // clarity setting falls below its default.
  static const _tintedLensBlur = 6.0;

  // The clearest setting drops the material's frost. This plain blur stands
  // in for it, so text passing under a bar does not print through its labels.
  static const _clearLensBlur = 3.0;

  // How much of the material's own color the clearest setting keeps.
  static const _clearVeil = 0.6;

  // A colored tint is a meaning, such as a state, and stays at every clarity.
  // A neutral one is only density, which the material sets by itself.
  static bool _isColored(Color? tint) {
    if (tint == null) return false;
    final channels = [tint.r, tint.g, tint.b]..sort();
    return channels.last - channels.first > 0.08;
  }

  /// Host tests cannot run shader filters; this lets them build the lens.
  @visibleForTesting
  static bool? debugShaderFilterSupport;

  /// Whether this device can draw a lens, honoring the test override.
  static bool get shaderFiltersSupported =>
      debugShaderFilterSupport ?? ImageFilter.isShaderFilterSupported;

  /// The phone bar uses blur independently of the effects budget of its page.
  static MornyeGlassLevel? get phoneChromeLevel {
    if (!usesMornyePhoneGlassSettings) return null;
    return shaderFiltersSupported
        ? MornyeGlassLevel.liquid
        : MornyeGlassLevel.frosted;
  }

  final Widget child;
  final bool blurEnabled;
  final double radius;
  final bool firstInGroup;
  final bool lastInGroup;
  final bool strongTint;
  final double? tintOpacity;
  final Color? tintColor;

  /// Paint the edge above the fill so tinted popovers retain a visible rim.
  final bool highlightBorder;
  final double refractionDepth;
  final bool smoothCorners;
  final double highlightIntensity;

  /// Reveal glass through its tint, without isolating the backdrop in opacity.
  final double glassProgress;

  /// Plain-page surfaces keep their tint without filtering a uniform backdrop.
  final bool samplesBackdrop;

  /// False for a surface as large as a sheet, which blurs its backdrop
  /// instead: the lens costs by the pixel on every frame.
  final bool refracts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final clarity = MornyeTheme.glassClarityOf(context);
    final motion = MornyeMovingGlass._of(context);
    final level = motion?.glassLevel ?? ref.watch(mornyeGlassLevelProvider);
    final reveal = glassProgress.clamp(0.0, 1.0);
    final translucent =
        reveal > 0 &&
        (motion?.glassLevel != null || blurEnabled) &&
        level != MornyeGlassLevel.flat &&
        clarity > 0 &&
        !ref.watch(
          mornyeGlassContrastBlockedProvider(
            MediaQuery.highContrastOf(context),
          ),
        );
    final dark = scheme.brightness == Brightness.dark;
    final outlines = MornyeTheme.glassOutlinesOf(context);
    final shape = BorderRadius.vertical(
      top: firstInGroup ? Radius.circular(radius) : Radius.zero,
      bottom: lastInGroup ? Radius.circular(radius) : Radius.zero,
    );
    var tint = scheme.surfaceContainerHigh;
    if (translucent) {
      final artworkTint = Theme.of(
        context,
      ).extension<MornyeTheme>()?.chromeSurface;
      var tintSource =
          tintColor ?? (dark ? scheme.surfaceContainerHigh : Colors.white);
      var opacity = tintOpacity ?? (strongTint ? 0.80 : 0.60);
      if (tintColor == null && artworkTint != null) {
        // The artwork color is already known; retain its hue with a richer
        // tint instead of a saturation filter over changing page content.
        final hsl = HSLColor.fromColor(scheme.surfaceContainerHigh);
        final coverTint = hsl
            .withSaturation((hsl.saturation * 1.6).clamp(0, 1))
            .toColor();
        tintSource = dark
            ? coverTint
            : Color.lerp(Colors.white, coverTint, 0.15)!;
        opacity = opacity.clamp(0.60, 1.0);
      }
      // Light glass needs a white veil over saturated or dark artwork.
      // Keep this in the existing fill so whitening adds no backdrop pass.
      var baseTint = tintSource.withValues(
        alpha: dark ? opacity * 0.82 : (opacity * 0.88).clamp(0.50, 1.0),
      );
      if (dark) {
        // Bound bright artwork with paint instead of filtering backdrop luma.
        baseTint = Color.alphaBlend(
          baseTint,
          Colors.black.withValues(alpha: 0.35),
        );
      }
      // Let the upper end of the clarity slider reveal more of the page. Keep
      // the tinted endpoint opaque and the single-pass blur budget unchanged.
      final tintStrength = (1 - clarity) * (1 - clarity);
      tint = Color.alphaBlend(
        scheme.surfaceContainerHigh.withValues(alpha: tintStrength),
        baseTint,
      );
    }
    final insideGlass =
        context.dependOnInheritedWidgetOfExactType<_GlassBackdropScope>() !=
        null;
    // At low clarity the tint obscures almost all detail. In particular, 10%
    // must not suddenly enable backdrop sampling on a mid-range GPU.
    final blurThreshold = level == MornyeGlassLevel.frosted ? 0.5 : 0.2;
    final sampleBackdrop =
        translucent &&
        samplesBackdrop &&
        !insideGlass &&
        clarity > blurThreshold;
    final moving = motion?.moving ?? false;
    final lensAvailable =
        refracts &&
        sampleBackdrop &&
        firstInGroup &&
        lastInGroup &&
        level == MornyeGlassLevel.liquid &&
        shaderFiltersSupported;
    final ownMaterial = lensAvailable && !strongTint && !_isColored(tintColor);
    final useAdaptiveBlur =
        ownMaterial && (moving || (motion?.alwaysAdaptiveBlur ?? false));
    final useLens = lensAvailable && !moving && !useAdaptiveBlur;
    // Clear glass softens the backdrop less. Keep the mid-range fallback at
    // its small blur budget, and reuse these filters in the lens renderer too.
    final filterIndex = level == MornyeGlassLevel.frosted
        ? 1
        : clarity >= 0.9
        ? 0
        : moving || useAdaptiveBlur
        ? 1
        : clarity >= 0.6
        ? 2
        : 3;
    // At the default clarity the lens is the glass package's iOS 27 material
    // untouched. Lower clarity lays Mornye's tint into it, higher thins it.
    final material = MornyeLiquidBackdrop.material(scheme.brightness);
    const rest = kDefaultMornyeGlassClarity;
    final tinted = ((rest - clarity) / (rest - 0.2)).clamp(0.0, 1.0);
    final thinned = ((clarity - rest) / (1 - rest)).clamp(0.0, 1.0);
    final cleared = ownMaterial ? thinned : 0.0;
    final veil = lerpDouble(1, _clearVeil, cleared)!;
    final materialTint = useAdaptiveBlur && cleared > 0
        ? material.glassColor.withValues(alpha: material.glassColor.a * veil)
        : material.glassColor;
    Color fillWith(Color glassColor) => Color.lerp(
      scheme.surfaceContainerHigh,
      ownMaterial ? Color.lerp(glassColor, tint, tinted) : tint,
      reveal,
    )!;
    // While the adaptive shader warms up, keep bright backdrops dim
    // enough for white controls using a single paint.
    final fill = fillWith(
      useAdaptiveBlur && dark
          ? Color.alphaBlend(const Color(0x73000000), materialTint)
          : materialTint,
    );
    final squircle = smoothCorners && firstInGroup && lastInGroup;
    // Child controls paint on this surface; never re-blur their parent.
    final content = _GlassBackdropScope(child: child);
    // Keep controls mounted while their background switches rendering paths.
    final backdropChild = motion == null ? content : const SizedBox.expand();
    final surface = DecoratedBox(
      decoration: squircle
          ? ShapeDecoration(color: fill, shape: MornyeSquircleBorder(radius))
          : BoxDecoration(color: fill, borderRadius: shape),
      child: backdropChild,
    );
    final ownShadows = [
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? 0.14 : 0.08),
        blurRadius: 8,
        blurStyle: BlurStyle.outer,
        offset: const Offset(0, 2),
      ),
    ];
    // The lens takes its material's shadow, which the dark material lacks.
    final shadows = !firstInGroup || !lastInGroup
        ? null
        : !lensAvailable
        ? ownShadows
        : BoxShadow.lerpList(ownShadows, [
            for (final shadow in material.shadow ?? const <BoxShadow>[])
              BoxShadow(
                color: shadow.color,
                blurRadius: shadow.blurRadius,
                blurStyle: BlurStyle.outer,
                offset: shadow.offset,
              ),
          ], reveal);
    // The lens tints, blurs and clips by itself, and reads the backdrop with
    // its group (`GlassBackdropGroup`) or alone.
    final lens = useLens
        ? MornyeLiquidBackdrop(
            borderRadius: shape,
            tint: ownMaterial && tinted == 0 && reveal == 1 ? null : fill,
            blurSigma: tinted > 0
                ? lerpDouble(material.blur, _tintedLensBlur, tinted)
                : lerpDouble(material.blur, _clearLensBlur, cleared),
            density: 1 - cleared,
            veil: veil,
            refractionDepth: refractionDepth * reveal,
            smoothCorners: squircle,
            highlightIntensity: highlightIntensity * reveal,
            child: backdropChild,
          )
        : null;
    final frosted = sampleBackdrop
        ? BackdropFilter.grouped(filter: _blurs[filterIndex], child: surface)
        : surface;
    final backdrop =
        lens ??
        (useAdaptiveBlur
            ? MornyeMotionGlass(
                sigma: _blurSigmas[filterIndex],
                tint: fillWith(materialTint),
                saturation: material.saturation,
                bodyShade: material.bodyShade,
                fallback: frosted,
              )
            : frosted);
    Widget clip(Widget child) => squircle
        ? ClipPath.shape(shape: MornyeSquircleBorder(radius), child: child)
        : ClipRRect(borderRadius: shape, child: child);

    return DecoratedBox(
      decoration: squircle
          ? ShapeDecoration(
              shape: MornyeSquircleBorder(radius),
              shadows: shadows,
            )
          : BoxDecoration(borderRadius: shape, boxShadow: shadows),
      child: CustomPaint(
        // The optical lens already draws its own rim. Avoid a second dark
        // contact stroke on top, particularly visible against light pages.
        foregroundPainter: outlines && (!useLens || highlightBorder)
            ? _MornyeGlassRim(
                shape: shape,
                firstInGroup: firstInGroup,
                lastInGroup: lastInGroup,
                illuminated: translucent && (!useLens || highlightBorder),
                emphasized: highlightBorder,
                dark: dark,
                smoothCorners: squircle,
                highlightIntensity: highlightIntensity * reveal,
              )
            : null,
        child: motion == null
            ? lens ?? clip(backdrop)
            : clip(
                Stack(
                  fit: StackFit.passthrough,
                  children: [
                    Positioned.fill(child: backdrop),
                    content,
                  ],
                ),
              ),
      ),
    );
  }
}

class _GlassBackdropScope extends InheritedWidget {
  const _GlassBackdropScope({required super.child});

  @override
  bool updateShouldNotify(_GlassBackdropScope oldWidget) => false;
}

/// Subtle edge definition without another offscreen layer or backdrop read.
class _MornyeGlassRim extends CustomPainter {
  const _MornyeGlassRim({
    required this.shape,
    required this.firstInGroup,
    required this.lastInGroup,
    required this.illuminated,
    required this.emphasized,
    required this.dark,
    required this.smoothCorners,
    required this.highlightIntensity,
  });

  final BorderRadius shape;
  final bool firstInGroup;
  final bool lastInGroup;
  final bool illuminated;
  final bool emphasized;
  final bool dark;
  final bool smoothCorners;
  final double highlightIntensity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    final outline = shape.toRRect(
      Rect.fromLTRB(
        0,
        firstInGroup ? 0 : -2,
        size.width,
        lastInGroup ? size.height : size.height + 2,
      ),
    );
    canvas.save();
    canvas.clipRect(bounds);
    void stroke(double inset, Paint paint) {
      if (smoothCorners) {
        canvas.drawPath(
          MornyeSquircleBorder(
            (shape.topLeft.x - inset).clamp(0, double.infinity),
          ).getOuterPath(bounds.deflate(inset)),
          paint,
        );
      } else {
        canvas.drawRRect(outline.deflate(inset), paint);
      }
    }

    stroke(
      0.25,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        // A thin contact edge must not paint a shadow under the whole glass.
        ..color = Colors.black.withValues(alpha: dark ? 0.5 : 0.16),
    );
    if (illuminated) {
      stroke(
        0.8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = emphasized ? 1 : 0.6
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.14, 0.5, 0.86, 1],
            colors:
                [
                      firstInGroup
                          ? Color(emphasized ? 0x88ffffff : 0x40ffffff)
                          : Colors.transparent,
                      Color(emphasized ? 0x26ffffff : 0x0dffffff),
                      const Color(0x0a000000),
                      Color(emphasized ? 0x20ffffff : 0x0dffffff),
                      lastInGroup
                          ? Color(emphasized ? 0x55ffffff : 0x26ffffff)
                          : Colors.transparent,
                    ]
                    .map(
                      (color) =>
                          color.withValues(alpha: color.a * highlightIntensity),
                    )
                    .toList(),
          ).createShader(bounds),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MornyeGlassRim oldDelegate) =>
      shape != oldDelegate.shape ||
      firstInGroup != oldDelegate.firstInGroup ||
      lastInGroup != oldDelegate.lastInGroup ||
      illuminated != oldDelegate.illuminated ||
      emphasized != oldDelegate.emphasized ||
      smoothCorners != oldDelegate.smoothCorners ||
      highlightIntensity != oldDelegate.highlightIntensity ||
      dark != oldDelegate.dark;
}

/// A searchable category chip; callers supply any glass around it.
class MornyeFilterChip extends StatelessWidget {
  const MornyeFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.tonal = true,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (isDesktopPlatform) {
      // A computer's scope capsule: small and gray, the chosen one darker.
      return Semantics(
        selected: selected,
        child: DesktopScopeCapsule(
          selected: selected,
          onPressed: onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon), const SizedBox(width: 5)],
              Flexible(child: Text(label)),
            ],
          ),
        ),
      );
    }
    final content = Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      child: Material(
        color: !tonal
            ? Colors.transparent
            : selected
            ? scheme.primary.withValues(alpha: 0.12)
            : MornyeTheme.controlFill(context, enabled: onTap != null),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: selected ? scheme.primary : scheme.onSurface,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return MornyeGlassPress(
      radius: 24,
      enabled: onTap != null,
      child: ClipRRect(borderRadius: BorderRadius.circular(24), child: content),
    );
  }
}

class MornyeNavigationIcon extends StatelessWidget {
  const MornyeNavigationIcon({
    super.key,
    required this.icon,
    required this.watchCount,
  });

  final IconData icon;
  final int Function(WidgetRef) watchCount;

  @override
  Widget build(BuildContext context) => NavigationBadge(
    watchCount: watchCount,
    child: MornyeSelectionForeground(child: Icon(icon)),
  );
}

class MornyeTabBar extends ConsumerWidget {
  const MornyeTabBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.blurEnabled,
    this.liquidGlass = true,
    this.hiddenIconIndices = const {},
    this.contentOpacity = const AlwaysStoppedAnimation(1),
    this.fold = const AlwaysStoppedAnimation(0),
    this.split = const AlwaysStoppedAnimation(0),
    this.splitWidth = 0,
  });

  /// Side of the circle the glass folds into.
  static const double foldedSize = 52;

  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool blurEnabled;
  final bool liquidGlass;
  final Set<int> hiddenIconIndices;

  /// Fade only the foreground so the backdrop can keep sampling the page.
  final Animation<double> contentOpacity;

  /// From 0, the full bar, to 1, the glass narrowed into a leading circle of
  /// [foldedSize]. It may overshoot, which makes the shape wobble as it lands.
  final Animation<double> fold;

  /// How far the glass has given [splitWidth] at its end to a control of its
  /// own beside it.
  final Animation<double> split;
  final double splitWidth;

  /// The floating layout also supplies the coordinates for collapsing icons.
  static bool usesLiquidGlass(
    BuildContext context, {
    required bool blurEnabled,
    required bool liquidGlass,
    required bool contrastBlocked,
  }) =>
      blurEnabled &&
      liquidGlass &&
      MornyeTheme.glassClarityOf(context) > 0 &&
      !MediaQuery.disableAnimationsOf(context) &&
      !contrastBlocked;

  Widget _capsule(double progress) => LayoutBuilder(
    builder: (context, constraints) => AnimatedBuilder(
      animation: Listenable.merge([fold, split]),
      builder: (context, _) {
        final amount = fold.value;
        return Align(
          alignment: AlignmentDirectional.bottomStart,
          child: SizedBox(
            width: lerpDouble(
              constraints.maxWidth - splitWidth * split.value,
              foldedSize,
              amount,
            ),
            height: lerpDouble(constraints.maxHeight, foldedSize, amount),
            child: MornyeGlass.navigation(
              blurEnabled: blurEnabled,
              tintOpacity: MornyeTheme.navigationOpacity(context),
              refractionDepth: 0.45 + 0.15 * progress,
              radius: lerpDouble(32, foldedSize / 2, amount)!,
              child: const SizedBox.expand(),
            ),
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final contrastBlocked = ref.watch(
      mornyeGlassContrastBlockedProvider(MediaQuery.highContrastOf(context)),
    );
    final floating = usesLiquidGlass(
      context,
      blurEnabled: blurEnabled,
      liquidGlass: liquidGlass,
      contrastBlocked: contrastBlocked,
    );
    final motion = MornyeMovingGlass._of(context);
    // Flat and adaptive bars scale on press without animating refraction.
    // The same capsule still follows the fold and changes in constraints.
    final flat = motion?.glassLevel == MornyeGlassLevel.flat;
    final adaptive = flat || motion?.alwaysAdaptiveBlur == true
        ? RepaintBoundary(child: _capsule(0))
        : null;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: floating ? 8 : 0),
      child: MornyeSelectionPill(
        contrastBlocked: contrastBlocked,
        selectionColor: scheme.primary,
        // A dark well keeps the accent glyph readable on dark glass.
        restingFill: scheme.brightness == Brightness.dark
            ? Colors.black.withValues(alpha: 0.42)
            : null,
        maskItemForeground: false,
        refractSelection: !flat,
        liquidInteraction:
            floating &&
            MornyeTheme.glassClarityOf(context) > 0.2 &&
            !(motion?.moving ?? false),
        labels: [for (final destination in destinations) destination.label],
        selectedIndex: selectedIndex,
        onChanged: onSelected,
        padding: EdgeInsets.symmetric(
          horizontal: floating ? 6 : 5,
          vertical: 5,
        ),
        interactionBuilder: (context, progress, child) => Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              // Only the capsule projects forward. Icons, labels and touch
              // coordinates stay fixed, and collapse never fades the backdrop.
              child: Transform.scale(
                scaleX: 1 + 0.025 * progress,
                scaleY: 1 + 0.06 * progress,
                child: adaptive ?? _capsule(progress),
              ),
            ),
            // The selection lens can swell beyond the capsule's clip.
            FadeTransition(opacity: contentOpacity, child: child),
          ],
        ),
        itemBuilder: (context, index, selected) {
          final destination = destinations[index];
          final color = selected ? scheme.primary : scheme.onSurface;
          // A plain icon and its label can share one moving mask. An icon
          // with a badge masks itself so the counter keeps its own colors.
          final separateIcon = destination.icon is MornyeNavigationIcon;
          final label = Text(
            destination.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: floating ? 11 : null,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          );
          final content = Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconTheme(
                data: IconThemeData(size: 25, color: color),
                child: Opacity(
                  opacity: hiddenIconIndices.contains(index) ? 0 : 1,
                  child: destination.icon,
                ),
              ),
              const SizedBox(height: 2),
              separateIcon ? MornyeSelectionForeground(child: label) : label,
            ],
          );
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: floating ? 0 : 6),
              child: separateIcon
                  ? content
                  : MornyeSelectionForeground(child: content),
            ),
          );
        },
      ),
    );
  }
}
