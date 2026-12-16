import 'dart:math';

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart' show MornyeSettingsTheme;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';

/// Sets the desktop Settings pane in the Mornye style. Inside it the shared
/// settings rows draw themselves as the reference app's Settings window form:
/// one centered column, checkboxes and push buttons in 13pt, notes in 11pt,
/// and a thin line closing each group. Text and row spacing shrink to match.
class MornyeSettingsForm extends StatelessWidget {
  const MornyeSettingsForm({super.key, required this.child});

  final Widget child;

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_FormScope>() != null;

  static final _themes = Expando<ThemeData>();

  static ThemeData _theme(ThemeData theme) {
    final text = theme.textTheme;
    TextStyle? sized(TextStyle? style, double size, [FontWeight? weight]) =>
        style?.copyWith(
          fontSize: size,
          fontWeight: weight,
          letterSpacing: 0,
          height: 1.25,
        );
    return theme.copyWith(
      scaffoldBackgroundColor: theme.colorScheme.surface,
      textTheme: text.copyWith(
        titleLarge: sized(text.titleLarge, 15, FontWeight.w600),
        titleMedium: sized(text.titleMedium, 13, FontWeight.w600),
        titleSmall: sized(text.titleSmall, 12, FontWeight.w600),
        bodyLarge: sized(text.bodyLarge, SettingsFormMetrics.textSize),
        bodyMedium: sized(text.bodyMedium, SettingsFormMetrics.noteSize),
        bodySmall: sized(text.bodySmall, SettingsFormMetrics.noteSize),
        labelLarge: sized(text.labelLarge, 13),
        labelMedium: sized(text.labelMedium, 11),
      ),
      extensions: [
        for (final extension in theme.extensions.values)
          if (extension is AppTokens)
            extension.copyWith(
              rowPaddingH: 0,
              rowPaddingV: 5,
              rowPaddingVCompact: 4,
              rowMinHeight: 24,
              minTouchTarget: 24,
            )
          else
            extension,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: _themes[theme] ??= _theme(theme),
      child: _FormScope(outside: theme, child: child),
    );
  }
}

/// Marks the form. Sheets and dialogs capture the themes they open from;
/// as the nearest one, this hands them the theme from outside the form.
class _FormScope extends InheritedTheme {
  const _FormScope({required this.outside, required super.child});

  final ThemeData outside;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      Theme(data: outside, child: child);

  @override
  bool updateShouldNotify(_FormScope oldWidget) => false;
}

/// Measured on 2x captures of the reference app's 650pt Settings window.
abstract final class SettingsFormMetrics {
  static const double width = 650;

  /// Group lines run 20pt in from the column's edges.
  static const double edge = 20;

  /// Checkboxes and buttons start here, past the label column.
  static const double controlStart = 180;
  static const double box = 16;
  static const double boxGap = 6.5;

  /// A labelled control's title ends this far before the control.
  static const double labelGap = 8;
  static const double textSize = 13;
  static const double noteSize = 11;
  static const double controlHeight = 22;
}

/// The column's leading edge and its inner span in a pane [maxWidth] wide.
({double left, double right, double controls}) settingsFormColumn(
  double maxWidth,
) {
  final width = min(maxWidth, SettingsFormMetrics.width);
  final left = (maxWidth - width) / 2;
  final controls = width < SettingsFormMetrics.width
      ? min(SettingsFormMetrics.controlStart, width * 0.2)
      : SettingsFormMetrics.controlStart;
  return (
    left: left,
    right: maxWidth - left - width + SettingsFormMetrics.edge,
    controls: left + controls,
  );
}

/// A hand-built settings row's padding: [elsewhere] outside the form, and
/// the form rows' 5 pt above and below inside it, where the group already
/// sets the row on the control column. A computer's Settings list starts
/// the row where its plain rows start.
EdgeInsetsGeometry settingsRowPadding(
  BuildContext context,
  EdgeInsetsGeometry elsewhere,
) => MornyeSettingsForm.of(context)
    ? const EdgeInsets.symmetric(vertical: 5)
    : MornyeSettingsTheme.desktopList(context)
    ? EdgeInsets.symmetric(horizontal: context.tokens.rowPaddingH, vertical: 8)
    : elsewhere;

TextStyle _text(BuildContext context, {Color? color, double? size}) {
  final theme = Theme.of(context);
  return TextStyle(
    fontFamily: theme.textTheme.bodyMedium?.fontFamily,
    fontFamilyFallback: theme.textTheme.bodyMedium?.fontFamilyFallback,
    fontSize: size ?? SettingsFormMetrics.textSize,
    height: 1.25,
    color: color ?? theme.colorScheme.onSurface,
  );
}

/// The fill of push buttons, pop-up buttons and segmented controls' tracks.
Color _bezel(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.075);

bool _light(BuildContext context) =>
    Theme.of(context).brightness == Brightness.light;

/// A raised control in the light theme: a thin rim and a soft shadow round
/// its white face, as native buttons and checkboxes draw.
const _lightRaised = [
  BoxShadow(color: Color(0x2E000000), spreadRadius: 0.5),
  BoxShadow(color: Color(0x1A000000), blurRadius: 1, offset: Offset(0, 0.5)),
];

/// A push or pop-up button's face: a flat fill in the dark theme, white and
/// raised in the light one.
BoxDecoration settingsFormButtonFace(
  BuildContext context, {
  bool enabled = true,
  bool held = false,
  bool focused = false,
}) {
  final colors = Theme.of(context).colorScheme;
  final light = _light(context);
  final fill = light ? Colors.white : _bezel(context);
  return BoxDecoration(
    color: !enabled
        ? light
              ? Colors.white.withValues(alpha: 0.6)
              : colors.onSurface.withValues(alpha: 0.04)
        : held
        ? _held(context, fill)
        : fill,
    borderRadius: BorderRadius.circular(6),
    boxShadow: focused
        ? _focusRing(context)
        : light
        ? _lightRaised
        : null,
  );
}

/// [base] as a native control shows it while held: lighter in the dark
/// theme and darker in the light one, at once, with no fade.
Color _held(BuildContext context, Color base) => Color.alphaBlend(
  Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.1),
  base,
);

/// The keyboard focus ring around a form control, in the accent color.
List<BoxShadow> _focusRing(BuildContext context) => [
  BoxShadow(
    color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
    spreadRadius: 3,
  ),
];

/// A form control's press handling, as on a native control: it highlights
/// the moment the pointer goes down, unhighlights if the press is cancelled,
/// and acts on release. Space and Enter press it while it has focus.
class _FormPress extends StatefulWidget {
  const _FormPress({required this.onPressed, required this.builder});

  /// Null disables the control.
  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, bool held, bool focused) builder;

  @override
  State<_FormPress> createState() => _FormPressState();
}

class _FormPressState extends State<_FormPress> {
  bool _held = false;
  bool _focused = false;

  void _hold(bool held) {
    if (_held != held) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = widget.onPressed;
    final enabled = onPressed != null;
    return FocusableActionDetector(
      enabled: enabled,
      mouseCursor: SystemMouseCursors.basic,
      onShowFocusHighlight: (focused) => setState(() => _focused = focused),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onPressed?.call();
            return null;
          },
        ),
      },
      // The pointer itself lights the control: a tap's down event waits
      // while a scroll view decides whether a drag starts.
      child: Listener(
        onPointerDown: (event) {
          if (enabled && event.buttons & kPrimaryButton != 0) _hold(true);
        },
        onPointerUp: (_) => _hold(false),
        onPointerCancel: (_) => _hold(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapCancel: enabled ? () => _hold(false) : null,
          onTap: onPressed,
          child: widget.builder(context, enabled && _held, enabled && _focused),
        ),
      ),
    );
  }
}

/// A text field: 13pt text in a 22pt box with a thin rim, ringed in the
/// accent while it has focus.
class SettingsFormTextField extends StatelessWidget {
  const SettingsFormTextField({
    super.key,
    required this.controller,
    this.hintText,
    this.enabled = true,
    this.maxLength,
    this.textCapitalization = TextCapitalization.none,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? hintText;
  final bool enabled;
  final int? maxLength;
  final TextCapitalization textCapitalization;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = _text(context);
    final rim = OutlineInputBorder(
      borderRadius: BorderRadius.circular(5),
      borderSide: BorderSide(
        color: colors.onSurface.withValues(alpha: 0.18),
        width: 0.5,
      ),
    );
    return TextField(
      controller: controller,
      enabled: enabled,
      maxLength: maxLength,
      textCapitalization: textCapitalization,
      textInputAction: TextInputAction.done,
      onSubmitted: onSubmitted,
      style: style,
      decoration: InputDecoration(
        isDense: true,
        hintText: hintText,
        hintStyle: style.copyWith(color: colors.onSurfaceVariant),
        filled: true,
        fillColor: _light(context)
            ? Colors.white
            : colors.onSurface.withValues(alpha: 0.05),
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        counterText: '',
        border: rim,
        enabledBorder: rim,
        disabledBorder: rim,
        focusedBorder: rim.copyWith(
          borderSide: BorderSide(color: colors.primary, width: 2),
        ),
      ),
    );
  }
}

/// A push button: its title in a rounded fill that lightens (or darkens)
/// at once while held, without the fade of a phone button.
class SettingsFormPushButton extends StatelessWidget {
  const SettingsFormPushButton({
    super.key,
    required this.title,
    required this.onPressed,
    this.titleColor,
  });

  final String title;
  final Color? titleColor;

  /// Null shows the button disabled.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    // Outside the form, a computer's panels use the window's capsule.
    if (!MornyeSettingsForm.of(context)) {
      final tinted = titleColor != null && titleColor != colors.error;
      return DesktopPushButton(
        label: tinted ? null : title,
        onPressed: onPressed,
        destructive: titleColor == colors.error,
        child: tinted
            ? Text(
                title,
                style: TextStyle(
                  color: titleColor!.withValues(alpha: enabled ? 1 : 0.35),
                ),
              )
            : null,
      );
    }
    return Semantics(
      button: true,
      enabled: enabled,
      child: _FormPress(
        onPressed: onPressed,
        builder: (context, held, focused) => DecoratedBox(
          decoration: settingsFormButtonFace(
            context,
            enabled: enabled,
            held: held,
            focused: focused,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: SettingsFormMetrics.controlHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Align(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _text(
                    context,
                    color: enabled
                        ? titleColor
                        : colors.onSurface.withValues(alpha: 0.35),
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

/// The room a group leaves before its controls, where a labelled row sets
/// its label right-aligned, as the reference app's "Streaming:" label.
class SettingsFormLabelColumn extends InheritedWidget {
  const SettingsFormLabelColumn({
    super.key,
    required this.width,
    required super.child,
  });

  final double width;

  static double? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SettingsFormLabelColumn>()
      ?.width;

  @override
  bool updateShouldNotify(SettingsFormLabelColumn oldWidget) =>
      oldWidget.width != width;
}

/// The rows of a group in the control column, closed by a thin line unless
/// [closed] is false.
class SettingsFormGroup extends StatelessWidget {
  const SettingsFormGroup({
    super.key,
    required this.children,
    this.closed = true,
  });

  final List<Widget> children;
  final bool closed;

  @override
  Widget build(BuildContext context) {
    final line = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.12);
    return LayoutBuilder(
      builder: (context, constraints) {
        final column = settingsFormColumn(constraints.maxWidth);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: column.controls,
                end: column.right,
              ),
              child: SettingsFormLabelColumn(
                width:
                    column.controls -
                    column.left -
                    SettingsFormMetrics.edge -
                    SettingsFormMetrics.labelGap,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: children,
                ),
              ),
            ),
            if (closed)
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  column.left + SettingsFormMetrics.edge,
                  8.5,
                  column.right,
                  12.5,
                ),
                child: SizedBox(height: 1, child: ColoredBox(color: line)),
              ),
          ],
        );
      },
    );
  }
}

/// A section title, bold in the control column, as the reference app's
/// Lossless Audio and Spatial Audio headings.
class SettingsFormHeader extends StatelessWidget {
  const SettingsFormHeader({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final column = settingsFormColumn(constraints.maxWidth);
      return Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          column.controls,
          0,
          column.right,
          6,
        ),
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: _text(context).copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      );
    },
  );
}

/// A title with an optional badge after it and a note under it.
class _TitleAndNote extends StatelessWidget {
  const _TitleAndNote({
    required this.title,
    this.titleColor,
    this.titleTrailing,
    this.note,
  });

  final String title;
  final Color? titleColor;
  final Widget? titleTrailing;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(title, style: _text(context, color: titleColor)),
            ),
            if (titleTrailing case final trailing?) ...[
              const SizedBox(width: 6),
              trailing,
            ],
          ],
        ),
        if (note != null && note.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(note, style: _text(context, size: SettingsFormMetrics.noteSize)),
        ],
      ],
    );
  }
}

/// A checkbox, or a radio button for one choice of several, with its title
/// and note; a click anywhere on it toggles.
class SettingsFormCheckRow extends StatelessWidget {
  const SettingsFormCheckRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.titleTrailing,
    this.note,
    this.radio = false,
  });

  final String title;
  final Widget? titleTrailing;
  final String? note;
  final bool value;

  /// Null shows the row disabled.
  final ValueChanged<bool>? onChanged;
  final bool radio;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    final colors = Theme.of(context).colorScheme;
    final light = _light(context);
    final fill = value
        ? colors.primary
        : light
        ? Colors.white
        : colors.onSurface.withValues(alpha: 0.1);
    Widget box(bool held, bool focused) => DecoratedBox(
      decoration: BoxDecoration(
        color: held ? _held(context, fill) : fill,
        borderRadius: BorderRadius.circular(
          radio ? SettingsFormMetrics.box / 2 : 4,
        ),
        boxShadow: focused
            ? _focusRing(context)
            : light && !value
            ? _lightRaised
            : null,
      ),
      child: SizedBox.square(
        dimension: SettingsFormMetrics.box,
        child: !value
            ? null
            : radio
            ? const Center(
                child: SizedBox.square(
                  dimension: 6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              )
            : const Icon(Icons.check_rounded, size: 13, color: Colors.white),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        checked: radio ? null : value,
        selected: radio ? value : null,
        inMutuallyExclusiveGroup: radio,
        enabled: onChanged != null,
        child: Opacity(
          opacity: onChanged == null ? 0.45 : 1,
          child: _FormPress(
            onPressed: onChanged == null
                ? null
                : () => onChanged(radio ? true : !value),
            builder: (context, held, focused) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  box(held, focused),
                  const SizedBox(width: SettingsFormMetrics.boxGap),
                  Expanded(
                    child: _TitleAndNote(
                      title: title,
                      titleTrailing: titleTrailing,
                      note: note,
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

/// A push button named [title] that opens or runs its setting, with its note
/// under it, as the reference app's Change and Reset buttons.
class SettingsFormButtonRow extends StatelessWidget {
  const SettingsFormButtonRow({
    super.key,
    required this.title,
    required this.onPressed,
    this.titleColor,
    this.titleTrailing,
    this.note,
    this.footer,
  });

  final String title;
  final Color? titleColor;
  final Widget? titleTrailing;
  final String? note;
  final Widget? footer;

  /// Null shows the button disabled.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    final footer = this.footer;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SettingsFormPushButton(
                  title: title,
                  titleColor: titleColor,
                  onPressed: onPressed,
                ),
              ),
              if (titleTrailing case final trailing?) ...[
                const SizedBox(width: 8),
                trailing,
              ],
            ],
          ),
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              note,
              style: _text(context, size: SettingsFormMetrics.noteSize),
            ),
          ],
          if (footer != null) ...[const SizedBox(height: 6), footer],
        ],
      ),
    );
  }
}

/// A setting with its own control at the trailing end, or plain text.
class SettingsFormTextRow extends StatelessWidget {
  const SettingsFormTextRow({
    super.key,
    required this.title,
    this.titleColor,
    this.titleTrailing,
    this.note,
    this.trailing,
    this.footer,
    this.onTap,
  });

  final String title;
  final Color? titleColor;
  final Widget? titleTrailing;
  final String? note;
  final Widget? trailing;
  final Widget? footer;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    final footer = this.footer;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: _TitleAndNote(
                    title: title,
                    titleColor: titleColor,
                    titleTrailing: titleTrailing,
                    note: note,
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 12), trailing],
              ],
            ),
            if (footer != null) ...[const SizedBox(height: 6), footer],
          ],
        ),
      ),
    );
  }
}

/// A small segmented control, each segment as wide as its label, for a
/// short choice inside the form.
class SettingsFormSegments extends StatelessWidget {
  const SettingsFormSegments({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.enabled = true,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final separator = colors.onSurface.withValues(alpha: 0.14);
    final segments = <Widget>[];
    for (final (index, label) in labels.indexed) {
      final selected = index == selectedIndex;
      if (index > 0) {
        final quiet = selected || index - 1 == selectedIndex;
        segments.add(
          SizedBox(
            width: 1,
            height: 12,
            child: ColoredBox(color: quiet ? Colors.transparent : separator),
          ),
        );
      }
      segments.add(
        Flexible(
          child: Semantics(
            button: true,
            selected: selected,
            inMutuallyExclusiveGroup: true,
            enabled: enabled,
            child: _FormPress(
              onPressed: enabled && !selected ? () => onChanged(index) : null,
              builder: (context, held, focused) => DecoratedBox(
                decoration: BoxDecoration(
                  color: selected
                      ? dark
                            ? colors.onSurface.withValues(alpha: 0.22)
                            : Colors.white
                      : held
                      ? colors.onSurface.withValues(alpha: 0.1)
                      : null,
                  borderRadius: BorderRadius.circular(4.5),
                  boxShadow: focused
                      ? _focusRing(context)
                      : selected && !dark
                      ? const [
                          BoxShadow(
                            color: Color(0x26000000),
                            blurRadius: 1.5,
                            offset: Offset(0, 0.5),
                          ),
                        ]
                      : null,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(context).copyWith(
                        fontWeight: selected
                            ? FontWeight.w500
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _bezel(context),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.all(1),
            child: SizedBox(
              height: SettingsFormMetrics.controlHeight - 2,
              child: Row(mainAxisSize: MainAxisSize.min, children: segments),
            ),
          ),
        ),
      ),
    );
  }
}

/// A slider with a thin track and a small white knob, as on the reference
/// app's Sound Enhancer. Its track spans the row, so the captions pages set
/// under its ends line up with them.
class SettingsFormSlider extends StatelessWidget {
  const SettingsFormSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.semanticFormatterCallback,
    this.centered = false,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double min;
  final double max;
  final int? divisions;
  final SemanticFormatterCallback? semanticFormatterCallback;

  /// Fills the track from its middle, for values either side of zero.
  final bool centered;

  static const _knob = Size(20, 14.5);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: SettingsFormMetrics.controlHeight,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 4,
          trackGap: 0,
          trackShape: _FormTrackShape(_knob.width / 2, centered: centered),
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
  }
}

/// A track painted across the row with its values mapped [reach] inside,
/// so the knob stays on the track at both ends, as a native slider's does.
class _FormTrackShape extends SliderTrackShape {
  const _FormTrackShape(this.reach, {required this.centered});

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
      max(0, parentBox.size.width - 2 * reach),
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
    final active = Rect.fromLTRB(
      min(start, thumbCenter.dx),
      track.top,
      max(start, thumbCenter.dx),
      track.bottom,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(active, radius),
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

/// A link row in the desktop Settings form: a small picture or glyph, the
/// title over its note and a small trailing glyph, on the control column.
class SettingsFormLinkRow extends StatelessWidget {
  const SettingsFormLinkRow({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailingIcon = Icons.chevron_right,
    this.onTap,
  });

  final Widget leading;
  final String title;
  final String? subtitle;

  /// What a click does: a chevron opens a page, a box with an arrow a link.
  final IconData trailingIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = this.subtitle;
    return Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        hoverColor: colors.onSurface.withValues(alpha: 0.05),
        highlightColor: colors.onSurface.withValues(alpha: 0.08),
        splashFactory: NoSplash.splashFactory,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              SizedBox.square(dimension: 24, child: Center(child: leading)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.bodyLarge),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (onTap != null)
                AppIcon.adaptive(
                  trailingIcon,
                  size: 14,
                  color: colors.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
