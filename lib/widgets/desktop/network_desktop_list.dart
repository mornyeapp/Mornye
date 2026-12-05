import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The side inset of the Network storage page on a Mornye computer, as the
/// Downloads page's rows.
const double networkDesktopInset = 25;

/// The hairline between rows of a Mornye desktop list.
Color networkDesktopRule(ColorScheme scheme) =>
    scheme.onSurface.withValues(alpha: 0.15);

/// The top of a Mornye computer page whose toolbar already names it: a
/// 12 pt gray line and a row of small capsules.
class NetworkDesktopHeader extends StatelessWidget {
  const NetworkDesktopHeader({
    super.key,
    this.details,
    this.actions = const [],
  });

  final String? details;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final details = this.details;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (details != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Text(
              details,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12,
                height: 16 / 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        if (actions.isNotEmpty) ...[
          SizedBox(height: details == null ? 0 : 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          ),
        ],
      ],
    );
  }
}

/// A 15 pt section heading of the Mornye desktop list.
class NetworkDesktopHeading extends StatelessWidget {
  const NetworkDesktopHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 26, bottom: 8),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// A short centered gray line for an empty or failed list, with an
/// optional 11 pt line and small button under it.
class NetworkDesktopNote extends StatelessWidget {
  const NetworkDesktopNote({
    super.key,
    required this.message,
    this.detail,
    this.action,
  });

  final String message;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final action = this.action;
    final detail = this.detail;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  height: 18 / 13,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (detail != null) ...[
                const SizedBox(height: 4),
                Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    height: 14 / 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (action != null) ...[const SizedBox(height: 14), action],
            ],
          ),
        ),
      ),
    );
  }
}

/// A small text capsule: 28 pt with a 13 pt label, in the accent for the
/// page's main action and a neutral fill otherwise. A press dims it.
class NetworkDesktopCapsule extends StatelessWidget {
  const NetworkDesktopCapsule({
    super.key,
    required this.label,
    required this.onPressed,
    this.prominent = false,
  });

  static const double height = 28;

  final String label;
  final VoidCallback? onPressed;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final enabled = onPressed != null;
    final fill = enabled && prominent
        ? scheme.primary
        : scheme.onSurface.withValues(
            alpha: enabled ? (dark ? 0.10 : 0.06) : (dark ? 0.05 : 0.04),
          );
    final foreground = !enabled
        ? scheme.onSurfaceVariant
        : prominent
        // White on the accent in both themes, as system accent buttons.
        ? Colors.white
        : scheme.onSurface;
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      minimumSize: const Size(64, height),
      borderRadius: BorderRadius.circular(height / 2),
      color: fill,
      disabledColor: fill,
      pressedOpacity: 0.6,
      onPressed: onPressed,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: foreground,
        ),
      ),
    );
  }
}

/// A gray glyph button with no fill: 24 pt with a 15 pt glyph, dimmed by
/// a press.
class NetworkDesktopGlyphButton extends StatelessWidget {
  const NetworkDesktopGlyphButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  static const double size = 24;

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: tooltip,
        enabled: onPressed != null,
        excludeSemantics: true,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size.square(size),
          pressedOpacity: 0.4,
          onPressed: onPressed,
          child: Icon(
            icon,
            size: 15,
            color: onPressed == null
                ? scheme.onSurfaceVariant.withValues(alpha: 0.4)
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A gray detail column at a row's end.
class NetworkDesktopColumn {
  const NetworkDesktopColumn(this.text, this.width, {this.end = false});

  final String text;
  final double width;

  /// Aligns the text to the column's end, as sizes are.
  final bool end;
}

/// A compact row of a Mornye desktop list on the window background: a
/// small gray glyph, a 13 pt name, gray detail columns at its end and a
/// hairline under it. A press dims it; [trailing] shows always, and
/// [hoverTrailing] only while the pointer or the focus is on the row.
class NetworkDesktopRow extends StatefulWidget {
  const NetworkDesktopRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.columns = const [],
    this.trailing = const [],
    this.hoverTrailing,
    this.rule = true,
  });

  static const double height = 36;

  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  final List<NetworkDesktopColumn> columns;
  final List<Widget> trailing;
  final Widget? hoverTrailing;
  final bool rule;

  @override
  State<NetworkDesktopRow> createState() => _NetworkDesktopRowState();
}

class _NetworkDesktopRowState extends State<NetworkDesktopRow> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  void _setPressed(bool value) {
    if (value != _pressed) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onTap = widget.onTap;
    final detail = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12,
      color: scheme.onSurfaceVariant,
    );
    final hoverTrailing = widget.hoverTrailing;
    final revealed = _hovered || _focused;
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
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Semantics(
          button: onTap != null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            onTapDown: onTap == null ? null : (_) => _setPressed(true),
            onTapUp: (_) => _setPressed(false),
            onTapCancel: () => _setPressed(false),
            child: SizedBox(
              height: NetworkDesktopRow.height,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: _focused
                      ? Border.all(color: scheme.primary, width: 2)
                      : null,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Stack(
                  children: [
                    if (widget.rule)
                      PositionedDirectional(
                        start: 30,
                        end: 0,
                        bottom: 0,
                        height: 1,
                        child: ColoredBox(color: networkDesktopRule(scheme)),
                      ),
                    Opacity(
                      opacity: _pressed ? 0.55 : 1,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 30,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  start: 2,
                                ),
                                child: Icon(
                                  widget.icon,
                                  size: 16,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontSize: 13,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          for (final column in widget.columns)
                            SizedBox(
                              width: column.width,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  start: 12,
                                ),
                                child: Text(
                                  column.text,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: column.end
                                      ? TextAlign.end
                                      : TextAlign.start,
                                  style: detail,
                                ),
                              ),
                            ),
                          if (hoverTrailing != null)
                            SizedBox(
                              width: NetworkDesktopGlyphButton.size + 8,
                              child: Visibility.maintain(
                                visible: revealed,
                                child: Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: hoverTrailing,
                                ),
                              ),
                            ),
                          for (final child in widget.trailing) ...[
                            const SizedBox(width: 8),
                            child,
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
