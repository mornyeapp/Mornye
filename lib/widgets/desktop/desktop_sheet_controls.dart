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
  });

  static const double height = 30;

  final String label;

  /// An 11 pt gray note after the label.
  final String? note;
  final Widget? leading;
  final Widget? labelTrailing;
  final bool selected;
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
    // The text lines up with a [DesktopPlainRow]'s title.
    final indent = leading == null ? 0.0 : 30.0;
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
                              child: SizedBox.square(
                                dimension: 16,
                                child: leading,
                              ),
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
                        if (widget.selected)
                          Icon(
                            CupertinoIcons.checkmark_alt,
                            size: 16,
                            color: scheme.primary,
                          ),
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
