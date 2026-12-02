import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// Whether a song's details take the desktop info layout: plain groups of
/// labeled rows instead of filled cards. Mornye on a computer only.
bool desktopInfoLayout(BuildContext context) =>
    isDesktopPlatform && context.isMornye;

/// Width of the right-aligned label column of a [DesktopInfoRow].
const double desktopInfoLabelWidth = 150;

/// Space between the label column and the value.
const double desktopInfoLabelGap = 10;

/// A group heading: 15pt semibold, as Home and Radio set their sections.
TextStyle desktopInfoHeadingStyle(BuildContext context) {
  final theme = Theme.of(context);
  return (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
    color: theme.colorScheme.onSurface,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.2,
  );
}

/// Body text of a group: 13pt on the window.
TextStyle desktopInfoValueStyle(BuildContext context) {
  final theme = Theme.of(context);
  return (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
    color: theme.colorScheme.onSurface,
    fontSize: 13,
    height: 1.35,
  );
}

/// Secondary text: 12pt gray.
TextStyle desktopInfoNoteStyle(BuildContext context) {
  final theme = Theme.of(context);
  return (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
    color: theme.colorScheme.onSurfaceVariant,
    fontSize: 12,
    height: 1.35,
  );
}

/// One group of an info page: a hairline, a [title] with an optional
/// [trailing] control at its end, then [children]. No fill or border.
class DesktopInfoSection extends StatelessWidget {
  const DesktopInfoSection({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.onTitleTap,
    this.onHeaderTap,
  });

  /// Makes the whole heading row a control, as a disclosure group's.
  final VoidCallback? onHeaderTap;

  final String title;
  final Widget? trailing;
  final List<Widget> children;

  /// Makes the title a link, marked by a 16pt chevron after it as Home's
  /// and Radio's section titles are.
  final VoidCallback? onTitleTap;

  @override
  Widget build(BuildContext context) {
    final heading = Text(title, style: desktopInfoHeadingStyle(context));
    final onTitleTap = this.onTitleTap;
    final Widget lead = onTitleTap == null
        ? Semantics(header: true, child: heading)
        : Semantics(
            header: true,
            button: true,
            label: title,
            onTap: onTitleTap,
            excludeSemantics: true,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTitleTap,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 1,
                  children: [
                    Flexible(child: heading),
                    Icon(
                      CupertinoIcons.chevron_right,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(height: 1, color: MornyeTheme.metadataDividerColor(context)),
        const SizedBox(height: 14),
        _tappable(
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 22),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: lead,
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
        if (children.isNotEmpty) const SizedBox(height: 8),
        ...children,
      ],
    );
  }

  Widget _tappable(Widget header) {
    final onHeaderTap = this.onHeaderTap;
    if (onHeaderTap == null) return header;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onHeaderTap,
        child: header,
      ),
    );
  }
}

/// A gray right-aligned [label] beside its [value], as an info window
/// sets them. [onTap] and [onSecondaryTap] work without any hover fill.
class DesktopInfoRow extends StatelessWidget {
  const DesktopInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.trailing,
    this.maxLines,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
  });

  final String label;
  final String value;
  final Widget? trailing;
  final int? maxLines;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// A right click, given its position in global coordinates.
  final ValueChanged<Offset>? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: desktopInfoLabelWidth,
            child: Padding(
              // Lines the 12pt label up with the 13pt value's baseline.
              padding: const EdgeInsets.only(top: 1.5),
              child: Text(
                label,
                textAlign: TextAlign.end,
                style: desktopInfoNoteStyle(context),
              ),
            ),
          ),
          const SizedBox(width: desktopInfoLabelGap),
          // A trailing glyph follows the value rather than the row's end.
          Flexible(
            child: Text(
              value,
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
              style: desktopInfoValueStyle(context),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 6),
            Padding(padding: const EdgeInsets.only(top: 2), child: trailing),
          ],
        ],
      ),
    );
    if (onTap == null && onLongPress == null && onSecondaryTap == null) {
      return row;
    }
    final secondary = onSecondaryTap;
    return MouseRegion(
      cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        onSecondaryTapUp: secondary == null
            ? null
            : (details) => secondary(details.globalPosition),
        child: row,
      ),
    );
  }
}

/// The window's one accent push button, such as Save: 22pt tall, white
/// 13pt text, darker at once while held.
class DesktopDefaultButton extends StatefulWidget {
  const DesktopDefaultButton({
    super.key,
    required this.title,
    required this.onPressed,
  });

  final String title;

  /// Null shows the button disabled.
  final VoidCallback? onPressed;

  @override
  State<DesktopDefaultButton> createState() => _DesktopDefaultButtonState();
}

class _DesktopDefaultButtonState extends State<DesktopDefaultButton> {
  bool _held = false;

  void _hold(bool held) {
    if (held != _held) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = widget.onPressed != null;
    final fill = !enabled
        ? colors.onSurface.withValues(alpha: 0.08)
        : _held
        ? Color.alphaBlend(Colors.black.withValues(alpha: 0.18), colors.primary)
        : colors.primary;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Listener(
        onPointerDown: (event) {
          if (enabled && event.buttons & kPrimaryButton != 0) _hold(true);
        },
        onPointerUp: (_) => _hold(false),
        onPointerCancel: (_) => _hold(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: Container(
            constraints: const BoxConstraints(minHeight: 22, minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              widget.title,
              maxLines: 1,
              style: desktopInfoValueStyle(context).copyWith(
                height: 1.25,
                // White on the accent in both themes, as a default button.
                color: enabled
                    ? Colors.white
                    : colors.onSurface.withValues(alpha: 0.35),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A text field with a thin rim, 13pt text, ringed in the accent while it
/// has focus, as an info window's editable fields.
InputDecoration desktopInfoFieldDecoration(
  BuildContext context, {
  String? hintText,
}) {
  final colors = Theme.of(context).colorScheme;
  final light = Theme.of(context).brightness == Brightness.light;
  final rim = OutlineInputBorder(
    borderRadius: BorderRadius.circular(5),
    borderSide: BorderSide(
      color: colors.onSurface.withValues(alpha: 0.18),
      width: 0.5,
    ),
  );
  return InputDecoration(
    isDense: true,
    hintText: hintText,
    hintStyle: desktopInfoValueStyle(
      context,
    ).copyWith(color: colors.onSurfaceVariant),
    filled: true,
    fillColor: light ? Colors.white : colors.onSurface.withValues(alpha: 0.05),
    contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    counterText: '',
    border: rim,
    enabledBorder: rim,
    disabledBorder: rim,
    focusedBorder: rim.copyWith(
      borderSide: BorderSide(color: colors.primary, width: 2),
    ),
  );
}

/// A bare gray glyph that dims while pressed: no fill, no ripple.
class DesktopGlyphButton extends StatefulWidget {
  const DesktopGlyphButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onPressed,
    this.size = 22,
    this.iconSize = 15,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  @override
  State<DesktopGlyphButton> createState() => _DesktopGlyphButtonState();
}

class _DesktopGlyphButtonState extends State<DesktopGlyphButton> {
  bool _held = false;

  void _hold(bool held) {
    if (held != _held) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        child: Listener(
          onPointerDown: (event) {
            if (enabled && event.buttons & kPrimaryButton != 0) _hold(true);
          },
          onPointerUp: (_) => _hold(false),
          onPointerCancel: (_) => _hold(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            child: SizedBox.square(
              dimension: widget.size,
              child: Icon(
                widget.icon,
                size: widget.iconSize,
                color: !enabled
                    ? color.withValues(alpha: 0.35)
                    : _held
                    ? color.withValues(alpha: 0.5)
                    : color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
