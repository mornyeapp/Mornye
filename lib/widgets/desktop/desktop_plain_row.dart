import 'package:material_ui/material_ui.dart';

/// The hairline of a Mornye desktop list.
Color desktopPlainRule(ColorScheme scheme) =>
    scheme.onSurface.withValues(alpha: 0.15);

/// A two-line row of a Mornye desktop list on its background, with no card:
/// a 16 pt gray glyph, a 13 pt title over an 11 pt gray line, [trailing] at
/// the end and a hairline under it. A press dims it.
class DesktopPlainRow extends StatefulWidget {
  const DesktopPlainRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.titleTrailing,
    this.trailing,
    this.footer,
    this.selected = false,
    this.onTap,
    this.rule = true,
  });

  static const double minHeight = 44;

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? titleTrailing;
  final Widget? trailing;

  /// Lines under the subtitle, such as a progress bar.
  final Widget? footer;

  /// Marks the current choice for screen readers; [trailing] draws it.
  final bool selected;
  final VoidCallback? onTap;
  final bool rule;

  @override
  State<DesktopPlainRow> createState() => _DesktopPlainRowState();
}

class _DesktopPlainRowState extends State<DesktopPlainRow> {
  bool _pressed = false;
  bool _focused = false;

  void _setPressed(bool value) {
    if (value != _pressed) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onTap = widget.onTap;
    final subtitle = widget.subtitle;
    final titleTrailing = widget.titleTrailing;
    final trailing = widget.trailing;
    final footer = widget.footer;
    final content = Row(
      children: [
        SizedBox(
          width: 30,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 2),
              child: Icon(
                widget.icon,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        height: 16 / 13,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  if (titleTrailing != null) ...[
                    const SizedBox(width: 6),
                    titleTrailing,
                  ],
                ],
              ),
              if (subtitle != null && subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    height: 14 / 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ?footer,
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing],
      ],
    );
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
          onTapDown: onTap == null ? null : (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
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
                    child: ColoredBox(color: desktopPlainRule(scheme)),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: DesktopPlainRow.minHeight,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Opacity(
                      opacity: _pressed ? 0.55 : 1,
                      child: content,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The full-width hairline between groups of [DesktopPlainRow]s.
class DesktopPlainDivider extends StatelessWidget {
  const DesktopPlainDivider({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: SizedBox(
      height: 1,
      width: double.infinity,
      child: ColoredBox(color: desktopPlainRule(Theme.of(context).colorScheme)),
    ),
  );
}
