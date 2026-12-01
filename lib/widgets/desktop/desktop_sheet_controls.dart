import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';

// The parts of the app's own sheets for Mornye on a computer, where a sheet
// is a small panel: bold 13 pt headings, plain rows, checkmarks for a
// choice and push buttons at the bottom end.

/// The side margin of a sheet's contents in its panel.
const double desktopSheetEdge = 22;

/// A 13 pt semibold heading over a group of a sheet.
class DesktopSheetHeading extends StatelessWidget {
  const DesktopSheetHeading(this.text, {super.key, this.top = 14});

  final String text;
  final double top;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 13,
            height: 16 / 13,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// One option of a single choice: a 16 pt [leading], a 13 pt [label] and an
/// accent checkmark on the chosen one, with a hairline under it.
class DesktopSheetChoiceRow extends StatefulWidget {
  const DesktopSheetChoiceRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
    this.note,
    this.labelTrailing,
    this.rule = true,
    this.leadingWidth = 30,
    this.trailing,
  });

  /// An action row: [trailing] sits at the end in place of a checkmark.
  const DesktopSheetChoiceRow.action({
    super.key,
    required this.label,
    required this.onTap,
    this.trailing,
    this.leading,
    this.rule = true,
    this.leadingWidth = 30,
  }) : selected = null,
       note = null,
       labelTrailing = null;

  static const double height = 30;

  final String label;

  /// Where the label starts; 30 lines it up with a [DesktopPlainRow]'s title.
  final double leadingWidth;

  /// An 11 pt gray note after the label.
  final String? note;
  final Widget? leading;
  final Widget? labelTrailing;
  final Widget? trailing;

  /// Null for an action row, which has no chosen state.
  final bool? selected;
  final VoidCallback? onTap;
  final bool rule;

  @override
  State<DesktopSheetChoiceRow> createState() => _DesktopSheetChoiceRowState();
}

class _DesktopSheetChoiceRowState extends State<DesktopSheetChoiceRow> {
  bool _pressed = false;
  bool _focused = false;

  void _press(bool value) {
    if (value != _pressed) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onTap = widget.onTap;
    final leading = widget.leading;
    final note = widget.note;
    final labelTrailing = widget.labelTrailing;
    final indent = leading == null ? 0.0 : widget.leadingWidth;
    return FocusableActionDetector(
      enabled: onTap != null,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onTap?.call();
            return null;
          },
        ),
      },
      child: Semantics(
        button: onTap != null,
        selected: widget.selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onTapDown: onTap == null ? null : (_) => _press(true),
          onTapUp: (_) => _press(false),
          onTapCancel: () => _press(false),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: _focused
                  ? Border.all(color: scheme.primary, width: 2)
                  : null,
              borderRadius: BorderRadius.circular(5),
            ),
            child: SizedBox(
              height: DesktopSheetChoiceRow.height,
              child: Stack(
                children: [
                  if (widget.rule)
                    PositionedDirectional(
                      start: indent,
                      end: 0,
                      bottom: 0,
                      height: 1,
                      child: ColoredBox(color: desktopPlainRule(scheme)),
                    ),
                  Opacity(
                    opacity: _pressed ? 0.55 : 1,
                    child: Row(
                      children: [
                        if (leading != null)
                          SizedBox(
                            width: indent,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: leading,
                            ),
                          ),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  widget.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontSize: 13,
                                    height: 16 / 13,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                              if (note != null && note.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    note,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 11,
                                      height: 14 / 11,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                              if (labelTrailing != null) ...[
                                const SizedBox(width: 6),
                                labelTrailing,
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (widget.selected == true)
                          Icon(
                            CupertinoIcons.checkmark_alt,
                            size: 16,
                            color: scheme.primary,
                          )
                        else
                          ?widget.trailing,
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small capsule push button with a 13 pt title. The [isDefault] one is
/// filled with the accent; a press darkens (or lightens) it at once.
class DesktopPushButton extends StatefulWidget {
  const DesktopPushButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isDefault = false,
    this.icon,
  });

  static const double height = 24;

  final String label;
  final bool isDefault;
  final IconData? icon;

  /// Null shows the button disabled.
  final VoidCallback? onPressed;

  @override
  State<DesktopPushButton> createState() => _DesktopPushButtonState();
}

class _DesktopPushButtonState extends State<DesktopPushButton> {
  bool _held = false;
  bool _focused = false;

  void _hold(bool value) {
    if (value != _held) setState(() => _held = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onPressed = widget.onPressed;
    final enabled = onPressed != null;
    final accent = widget.isDefault && enabled;
    final base = accent
        ? scheme.primary
        : scheme.onSurface.withValues(
            alpha: !enabled
                ? 0.04
                : theme.brightness == Brightness.dark
                ? 0.14
                : 0.08,
          );
    final fill = _held
        ? Color.alphaBlend(
            (accent ? Colors.black : scheme.onSurface).withValues(alpha: 0.12),
            base,
          )
        : base;
    // A default button's title is white on any accent, as the system draws it.
    final foreground = accent
        ? Colors.white
        : scheme.onSurface.withValues(alpha: enabled ? 1 : 0.35);
    final icon = widget.icon;
    return Semantics(
      button: true,
      enabled: enabled,
      child: FocusableActionDetector(
        enabled: enabled,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              onPressed?.call();
              return null;
            },
          ),
        },
        child: Listener(
          onPointerDown: (event) {
            if (enabled && event.buttons & kPrimaryButton != 0) _hold(true);
          },
          onPointerUp: (_) => _hold(false),
          onPointerCancel: (_) => _hold(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onPressed,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: fill,
                shape: const StadiumBorder(),
                shadows: _focused
                    ? [
                        BoxShadow(
                          color: scheme.primary.withValues(alpha: 0.5),
                          spreadRadius: 3,
                        ),
                      ]
                    : null,
              ),
              child: SizedBox(
                height: DesktopPushButton.height,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 13, color: foreground),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 13,
                            height: 16 / 13,
                            fontWeight: FontWeight.w500,
                            color: foreground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The push buttons at the bottom end of a sheet, the default one last.
class DesktopSheetButtons extends StatelessWidget {
  const DesktopSheetButtons({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 16),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.end,
      spacing: 8,
      children: children,
    ),
  );
}

/// A 13 pt label with its value in 12 pt gray at the end, over a control.
class DesktopValueLabel extends StatelessWidget {
  const DesktopValueLabel({
    super.key,
    required this.title,
    required this.value,
    this.enabled = true,
  });

  final String title;
  final String value;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                height: 16 / 13,
                color: colors.onSurface,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              height: 15 / 12,
              color: colors.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// A thin slider: a 4 pt track in the accent and a small white knob, with
/// no bubble, ticks or halo. [centered] fills from the middle.
class DesktopSlider extends StatelessWidget {
  const DesktopSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.semanticLabel,
    this.semanticFormatterCallback,
    this.centered = false,
  });

  static const double height = 20;
  static const Size _knob = Size(20, 14.5);

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double min;
  final double max;
  final int? divisions;
  final String? semanticLabel;
  final SemanticFormatterCallback? semanticFormatterCallback;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final slider = SizedBox(
      height: height,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 4,
          trackGap: 0,
          trackShape: _ThinTrackShape(_knob.width / 2, centered: centered),
          thumbShape: const _KnobShape(_knob),
          overlayShape: SliderComponentShape.noOverlay,
          tickMarkShape: SliderTickMarkShape.noTickMark,
          showValueIndicator: ShowValueIndicator.never,
          activeTrackColor: colors.primary,
          inactiveTrackColor: colors.onSurface.withValues(alpha: 0.15),
          disabledActiveTrackColor: colors.onSurface.withValues(alpha: 0.3),
          disabledInactiveTrackColor: colors.onSurface.withValues(alpha: 0.1),
        ),
        child: Slider(
          padding: EdgeInsets.zero,
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          semanticFormatterCallback: semanticFormatterCallback,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ),
    );
    final label = semanticLabel;
    if (label == null) return slider;
    return MergeSemantics(
      child: Semantics(label: label, child: slider),
    );
  }
}

/// A track across the whole width whose values map [reach] inside it, so
/// the knob stays on the track at both ends.
class _ThinTrackShape extends SliderTrackShape {
  const _ThinTrackShape(this.reach, {required this.centered});

  final double reach;
  final bool centered;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final height = sliderTheme.trackHeight ?? 4;
    return Rect.fromLTWH(
      offset.dx + reach,
      offset.dy + (parentBox.size.height - height) / 2,
      (parentBox.size.width - 2 * reach).clamp(0.0, double.infinity),
      height,
    );
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final mapped = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    final track = Rect.fromLTRB(
      mapped.left - reach,
      mapped.top,
      mapped.right + reach,
      mapped.bottom,
    );
    final radius = Radius.circular(track.height / 2);
    final canvas = context.canvas;
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, radius),
      Paint()
        ..color =
            (isEnabled
                ? sliderTheme.inactiveTrackColor
                : sliderTheme.disabledInactiveTrackColor) ??
            Colors.white24,
    );
    final start = centered
        ? mapped.center.dx
        : textDirection == TextDirection.rtl
        ? track.right
        : track.left;
    final from = start < thumbCenter.dx ? start : thumbCenter.dx;
    final to = start < thumbCenter.dx ? thumbCenter.dx : start;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(from, track.top, to, track.bottom),
        radius,
      ),
      Paint()
        ..color =
            (isEnabled
                ? sliderTheme.activeTrackColor
                : sliderTheme.disabledActiveTrackColor) ??
            Colors.white,
    );
  }
}

class _KnobShape extends SliderComponentShape {
  const _KnobShape(this.size);

  final Size size;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => size;

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final knob = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: size.width, height: size.height),
      Radius.circular(size.height / 2),
    );
    final canvas = context.canvas;
    canvas.drawRRect(
      knob.shift(const Offset(0, 0.5)),
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
    );
    canvas.drawRRect(
      knob,
      Paint()
        ..color = Color.lerp(
          const Color(0xff9a9a9a),
          Colors.white,
          enableAnimation.value,
        )!,
    );
  }
}

/// A small segmented control: 22 pt high, 12 pt titles, the chosen segment
/// raised on a quiet bezel.
class DesktopSegmentedControl<T> extends StatelessWidget {
  const DesktopSegmentedControl({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.semanticLabel,
  });

  static const double height = 22;

  final List<(T, String)> options;
  final T? selected;

  /// Null shows the control disabled.
  final ValueChanged<T>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    final onChanged = this.onChanged;
    return Semantics(
      label: semanticLabel,
      container: true,
      child: Opacity(
        opacity: onChanged == null ? 0.45 : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.onSurface.withValues(alpha: light ? 0.06 : 0.1),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.all(1),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (value, label) in options)
                  _Segment(
                    label: label,
                    selected: value == selected,
                    onTap: onChanged == null ? null : () => onChanged(value),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? light
                      ? Colors.white
                      : colors.onSurface.withValues(alpha: 0.22)
                : null,
            borderRadius: BorderRadius.circular(5),
            boxShadow: selected && light
                ? const [BoxShadow(color: Color(0x26000000), blurRadius: 1)]
                : null,
          ),
          child: SizedBox(
            height: DesktopSegmentedControl.height - 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    height: 15 / 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
