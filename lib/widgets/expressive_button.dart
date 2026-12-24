import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressGive;

/// Under this, a Mornye phone or tablet draws the shared button as an accent
/// text action, as the reference app's empty pages offer their next step.
class MornyePlainActionScope extends InheritedWidget {
  const MornyePlainActionScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MornyePlainActionScope>() != null;

  @override
  bool updateShouldNotify(MornyePlainActionScope oldWidget) => false;
}

/// Expressive actions retain caller colors, disabled states and flexible labels.
class ExpressiveButton extends StatelessWidget {
  const ExpressiveButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.icon,
    this.style,
    this.outlined = false,
    this.tonal = false,
    this.text = false,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final Widget? icon;
  final ButtonStyle? style;
  final bool outlined;
  final bool tonal;

  /// Low-emphasis action without a container, like [TextButton].
  final bool text;

  /// [style] with its text style in the theme's font: a button's own text
  /// style replaces the theme's label style whole, family included.
  static ButtonStyle? _inThemeFont(BuildContext context, ButtonStyle? style) {
    final text = style?.textStyle;
    final family = Theme.of(context).textTheme.labelLarge?.fontFamily;
    if (style == null || text == null || family == null) return style;
    return style.copyWith(
      textStyle: WidgetStateProperty.resolveWith((states) {
        final resolved = text.resolve(states);
        return resolved == null || resolved.fontFamily != null
            ? resolved
            : resolved.copyWith(fontFamily: family);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final icon = this.icon == null ? null : symbolIconWidget(this.icon!);
    final style = _inThemeFont(context, this.style);
    if (context.isMornye) {
      // A desktop block that asks for it gets the capsule push button,
      // unless the caller chose the button's colors.
      if (isDesktopPlatform &&
          DesktopPushButtonScope.of(context) &&
          style?.backgroundColor == null &&
          style?.foregroundColor == null) {
        return DesktopPushButton(
          onPressed: onPressed,
          accent: !(tonal || outlined || text),
          child: child,
        );
      }
      if (!isDesktopPlatform &&
          MornyePlainActionScope.of(context) &&
          style?.backgroundColor == null &&
          style?.foregroundColor == null) {
        return _buildMornyePlain(context);
      }
      return _buildMornye(context, icon: icon, style: style);
    }
    final animate = materialExpressiveEnabled(context);
    const target = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size.square(48)),
    );
    final effectiveStyle = animate
        ? style?.merge(target) ?? target
        : (style ?? const ButtonStyle()).copyWith(
            animationDuration: Duration.zero,
          );
    final button = switch ((text, outlined, tonal)) {
      (true, _, _) => TextButton.icon(
        onPressed: onPressed,
        style: effectiveStyle,
        icon: icon,
        label: child,
      ),
      (_, true, _) => OutlinedButton.icon(
        onPressed: onPressed,
        style: effectiveStyle,
        icon: icon,
        label: child,
      ),
      (_, _, true) => FilledButton.tonalIcon(
        onPressed: onPressed,
        style: effectiveStyle,
        icon: icon,
        label: child,
      ),
      _ => FilledButton.icon(
        onPressed: onPressed,
        style: effectiveStyle,
        icon: icon,
        label: child,
      ),
    };
    return animate
        ? PhonePressGive(enabled: onPressed != null, child: button)
        : button;
  }

  Widget _buildMornyePlain(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return CupertinoButton(
      onPressed: onPressed,
      padding: EdgeInsets.symmetric(horizontal: context.tokens.gapMd),
      minimumSize: const Size(44, 44),
      child: DefaultTextStyle(
        style: theme.textTheme.bodyLarge!.copyWith(
          fontSize: 17,
          color: onPressed == null
              ? colors.onSurfaceVariant.withValues(alpha: 0.5)
              : colors.primary,
        ),
        textAlign: TextAlign.center,
        child: child,
      ),
    );
  }

  Widget _buildMornye(
    BuildContext context, {
    required Widget? icon,
    required ButtonStyle? style,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final states = <WidgetState>{if (onPressed == null) WidgetState.disabled};
    final customBg = style?.backgroundColor?.resolve(states);
    final customFg = style?.foregroundColor?.resolve(states);
    final Color background;
    final Color foreground;
    if (text) {
      background = customBg ?? Colors.transparent;
      foreground =
          customFg ??
          (onPressed == null
              ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
              : scheme.primary);
    } else if (outlined) {
      background = customBg ?? Colors.transparent;
      foreground =
          customFg ??
          (onPressed == null
              ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
              : scheme.primary);
    } else if (tonal) {
      background =
          customBg ??
          MornyeTheme.controlFill(context, enabled: onPressed != null);
      foreground =
          customFg ??
          (onPressed == null
              ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
              : scheme.onSurface);
    } else {
      background =
          customBg ??
          (onPressed == null
              ? MornyeTheme.controlFill(context, enabled: false)
              : scheme.primary);
      foreground =
          customFg ??
          (onPressed == null
              ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
              : scheme.onPrimary);
    }
    final radius = context.tokens.radiusControl;
    final minSize = style?.minimumSize?.resolve(states);
    final padding =
        style?.padding?.resolve(states) ??
        EdgeInsets.symmetric(
          horizontal: text ? 12 : 18,
          vertical: text ? 10 : 12,
        );
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[icon, const SizedBox(width: 8)],
        Flexible(child: child),
      ],
    );
    Widget button = CupertinoButton(
      onPressed: onPressed,
      color: background == Colors.transparent ? null : background,
      disabledColor: text || outlined
          ? Colors.transparent
          : MornyeTheme.controlFill(context, enabled: false),
      padding: padding,
      borderRadius: BorderRadius.circular(radius),
      minimumSize: minSize == null || minSize == Size.zero
          ? const Size(44, 44)
          : minSize,
      child: DefaultTextStyle(
        style:
            (style?.textStyle?.resolve(states) ?? theme.textTheme.labelLarge!)
                .copyWith(color: foreground, fontWeight: FontWeight.w600),
        child: IconTheme(
          data: IconThemeData(color: foreground, size: 20),
          child: row,
        ),
      ),
    );
    if (outlined) {
      final side =
          style?.side?.resolve(states) ??
          BorderSide(color: scheme.outlineVariant);
      button = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.fromBorderSide(side),
        ),
        child: button,
      );
    }
    if (minSize != null && (minSize.width > 0 || minSize.height > 0)) {
      button = ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: minSize.width,
          minHeight: minSize.height,
        ),
        child: button,
      );
    }
    return button;
  }
}
