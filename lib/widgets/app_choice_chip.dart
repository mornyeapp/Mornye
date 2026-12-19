import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopScopeCapsule;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/settings_group.dart'
    show SettingsGroupOnSheet, materialPhoneLayout, settingsRowsConnected;

/// A single tonal selection inside a sheet, without a second glass layer.
///
/// On a Material phone the chip gives under a press and its fill and label
/// ease to the new selection.
class AppChoiceChip extends StatelessWidget {
  const AppChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.singleChoice = false,
    this.icon,
    this.count,
    this.leading,
    this.recommended = false,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final bool singleChoice;
  final Widget? icon;
  final int? count;

  /// Drawn before the label in place of [icon] and not tinted: a service's
  /// picture (about 18 dp) or a status dot ([AppChoiceChipDot]).
  final Widget? leading;

  /// Marks the choice the app suggests with a small star after the label;
  /// screen readers hear it too.
  final bool recommended;

  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  /// The star of a [recommended] chip, in the size and colour around it.
  Widget _star(BuildContext context, {double? size, Color? color}) => Tooltip(
    message: context.l10n.choiceRecommended,
    excludeFromSemantics: true,
    child: AppIcon(Icons.star_rounded, size: size, color: color),
  );

  /// A [recommended] chip is heard as one, with the mark as its hint.
  Widget _announced(BuildContext context, Widget chip) => recommended
      ? MergeSemantics(
          child: Semantics(hint: context.l10n.choiceRecommended, child: chip),
        )
      : chip;

  /// Between the roles of a quiet and a chosen phone chip, [shown] of the
  /// way to chosen; exact at either end.
  static Color _mix(Color rest, Color chosen, double shown) => shown <= 0
      ? rest
      : shown >= 1
      ? chosen
      : Color.lerp(rest, chosen, shown)!;

  /// The theme of a phone chip [shown] of the way to chosen: the low fill
  /// and the quiet label ease into the selected container and its content
  /// colour, and back. At rest it is the theme's own pill.
  static M3EThemeData _phoneTheme(
    M3EThemeData m3e, {
    required Color quiet,
    required bool selected,
    required double shown,
  }) {
    final scheme = m3e.colorScheme;
    return m3e.copyWith(
      colorScheme: selected
          ? scheme.copyWith(
              surfaceContainerLow: quiet,
              secondaryContainer: _mix(quiet, scheme.secondaryContainer, shown),
              onSecondaryContainer: _mix(
                scheme.onSurfaceVariant,
                scheme.onSecondaryContainer,
                shown,
              ),
            )
          : scheme.copyWith(
              surfaceContainerLow: _mix(
                quiet,
                scheme.secondaryContainer,
                shown,
              ),
              onSurfaceVariant: _mix(
                scheme.onSurfaceVariant,
                scheme.onSecondaryContainer,
                shown,
              ),
            ),
      chipTheme: m3e.chipTheme.copyWith(
        cornerRadius: m3e.chipTheme.height / 2,
        elevatedElevation: 0,
      ),
    );
  }

  /// Straight on a phone sheet a quiet chip takes the step a group takes
  /// there, so it shows without a box; in a group it keeps the theme's fill.
  static Color? _sheetFill(BuildContext context) =>
      materialPhoneLayout(context) &&
          SettingsGroupOnSheet.of(context) &&
          !settingsRowsConnected(context)
      ? Theme.of(context).colorScheme.surfaceContainerHigh
      : null;

  @override
  Widget build(BuildContext context) {
    if (materialExpressiveEnabled(context) && label is Text) {
      final text = label as Text;
      final colors = Theme.of(context).colorScheme;
      final phone = materialPhoneLayout(context);
      final sheetFill = _sheetFill(context);
      final trailing = recommended
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [if (count != null) Text('$count'), _star(context)],
            )
          : count == null
          ? null
          : Text('$count');
      final leadingMark =
          leading ?? (icon == null ? null : symbolIconWidget(icon!));
      M3EChip chipWith(Widget? leading) => M3EChip(
        label: text.data ?? text.textSpan?.toPlainText() ?? '',
        leading: leading,
        trailing: trailing,
        type: M3EChipType.filter,
        selected: selected,
        // On phones an unselected chip takes the elevated chip's
        // neutral fill in place of the outline.
        elevated: phone && !selected,
        onPressed: onSelected == null ? null : () => onSelected!(!selected),
      );
      return MaterialExpressiveScope(
        child: Builder(
          builder: (context) {
            if (!phone) return _announced(context, chipWith(leadingMark));
            // The theme's pill, as the reduced-motion chip draws it: the
            // selected container when chosen, else the low fill; no outline
            // or shadow. A change of selection eases between the two on the
            // effects spring, the chip gives under a press, and a band
            // around it takes taps up to 48 dp without laying out larger.
            final m3e = M3ETheme.of(context);
            final scheme = m3e.colorScheme;
            final ease = AppMotion.effects(context, _still);
            return _announced(
              context,
              _TapBand(
                minExtent: context.tokens.minTouchTarget,
                child: PhonePressGive(
                  enabled: onSelected != null,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: selected ? 1 : 0),
                    duration: ease.duration,
                    curve: ease.curve,
                    builder: (context, shown, _) => M3ETheme(
                      data: _phoneTheme(
                        m3e,
                        quiet: sheetFill ?? colors.surfaceContainerLow,
                        selected: selected,
                        shown: shown,
                      ),
                      child: chipWith(
                        // An icon moves between its two colours with the
                        // label; at rest the chip colours it itself.
                        leadingMark == null || shown <= 0 || shown >= 1
                            ? leadingMark
                            : IconTheme.merge(
                                data: IconThemeData(
                                  color: _mix(
                                    scheme.primary,
                                    scheme.onSecondaryContainer,
                                    shown,
                                  ),
                                ),
                                child: leadingMark,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    if (!context.isMornye) {
      final icon =
          leading ?? (this.icon == null ? null : symbolIconWidget(this.icon!));
      final content = count == null && !recommended
          ? label
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                label,
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text('$count'),
                ],
                if (recommended) ...[
                  const SizedBox(width: 6),
                  _star(context, size: 16),
                ],
              ],
            );
      final sheetFill = _sheetFill(context);
      final themed = ChipTheme.of(context).color;
      final color = sheetFill == null
          ? null
          : WidgetStateProperty.resolveWith<Color?>(
              (states) =>
                  states.contains(WidgetState.selected) ||
                      states.contains(WidgetState.disabled)
                  ? themed?.resolve(states)
                  : sheetFill,
            );
      if (singleChoice) {
        return _announced(
          context,
          ChoiceChip(
            label: content,
            avatar: icon,
            color: color,
            selected: selected,
            onSelected: onSelected,
          ),
        );
      }
      return _announced(
        context,
        FilterChip(
          label: content,
          avatar: icon,
          color: color,
          selected: selected,
          onSelected: onSelected,
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    if (isDesktopPlatform) {
      // A computer's scope capsule: small and gray, the chosen one darker.
      return _announced(
        context,
        Semantics(
          selected: selected,
          child: DesktopScopeCapsule(
            selected: selected,
            onPressed: onSelected == null ? null : () => onSelected!(!selected),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 5)],
                Flexible(child: label),
                if (count != null) ...[
                  const SizedBox(width: 5),
                  Text('$count'),
                ],
                if (recommended) ...[
                  const SizedBox(width: 5),
                  _star(context, size: 12),
                ],
              ],
            ),
          ),
        ),
      );
    }
    final foreground = onSelected == null
        ? scheme.onSurfaceVariant
        : selected
        ? scheme.primary
        : scheme.onSurface;
    return _announced(
      context,
      Semantics(
        selected: selected,
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          borderRadius: BorderRadius.circular(24),
          color: selected
              ? scheme.primary.withValues(alpha: 0.12)
              : MornyeTheme.controlFill(context),
          disabledColor: MornyeTheme.controlFill(context, enabled: false),
          onPressed: onSelected == null ? null : () => onSelected!(!selected),
          child: DefaultTextStyle(
            style: Theme.of(context).textTheme.bodyMedium!.copyWith(
              color: foreground,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 8),
                ] else if (icon != null) ...[
                  icon!,
                  const SizedBox(width: 8),
                ],
                if (selected) ...[
                  Icon(CupertinoIcons.check_mark, size: 18, color: foreground),
                  const SizedBox(width: 8),
                ],
                Flexible(child: label),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text('$count'),
                ],
                if (recommended) ...[
                  const SizedBox(width: 6),
                  _star(context, size: 12, color: foreground),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small round status mark for [AppChoiceChip.leading], such as whether a
/// service answers; the caller names the state in [tooltip].
class AppChoiceChipDot extends StatelessWidget {
  const AppChoiceChipDot({super.key, required this.color, this.tooltip});

  final Color color;

  /// What the dot means, shown on a long press and read by screen readers.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final dot = SizedBox.square(
      dimension: 8,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
    final message = tooltip;
    return message == null ? dot : Tooltip(message: message, child: dot);
  }
}

/// Takes taps in a band around a chip smaller than [minExtent], without
/// laying out larger, so a 32 dp chip in a wrap is as easy to hit as 48 dp.
class _TapBand extends SingleChildRenderObjectWidget {
  const _TapBand({required this.minExtent, required super.child});

  final double minExtent;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTapBand(minExtent);

  @override
  void updateRenderObject(BuildContext context, _RenderTapBand renderObject) {
    renderObject.minExtent = minExtent;
  }
}

class _RenderTapBand extends RenderProxyBox {
  _RenderTapBand(this.minExtent);

  double minExtent;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) {
      return super.hitTest(result, position: position);
    }
    final child = this.child;
    final dx = math.max(0.0, (minExtent - size.width) / 2);
    final dy = math.max(0.0, (minExtent - size.height) / 2);
    final band = Rect.fromLTRB(-dx, -dy, size.width + dx, size.height + dy);
    if (child == null || !band.contains(position) || !_nearest(position)) {
      return false;
    }
    // The chip takes the tap at its nearest point, as if pressed there.
    final inside = Offset(
      position.dx.clamp(0.0, size.width - 0.01),
      position.dy.clamp(0.0, size.height - 0.01),
    );
    return result.addWithRawTransform(
      transform: MatrixUtils.forceToPoint(inside),
      position: inside,
      hitTest: (result, _) => child.hitTest(result, position: inside),
    );
  }

  /// Whether no neighbour holds [position] or lies nearer to it, so two
  /// chips a few dp apart split the space between them.
  bool _nearest(Offset position) {
    RenderBox own = this;
    for (
      var up = own.parent;
      up is RenderProxyBox && up.size == own.size;
      up = own.parent
    ) {
      own = up;
    }
    final parent = own.parent;
    final ownData = own.parentData;
    if (parent
            is! ContainerRenderObjectMixin<
              RenderBox,
              ContainerBoxParentData<RenderBox>
            > ||
        ownData is! BoxParentData) {
      return true;
    }
    final point = position + ownData.offset;
    final ownRect = ownData.offset & own.size;
    final ownDistance = _distance(ownRect, point);
    for (
      var sibling = parent.firstChild;
      sibling != null;
      sibling = parent.childAfter(sibling)
    ) {
      if (identical(sibling, own) || !sibling.hasSize) continue;
      final data = sibling.parentData! as BoxParentData;
      if (_distance(data.offset & sibling.size, point) <= ownDistance) {
        return false;
      }
    }
    return true;
  }

  static double _distance(Rect rect, Offset point) {
    final dx = math.max(
      0.0,
      math.max(rect.left - point.dx, point.dx - rect.right),
    );
    final dy = math.max(
      0.0,
      math.max(rect.top - point.dy, point.dy - rect.bottom),
    );
    return math.sqrt(dx * dx + dy * dy);
  }
}
