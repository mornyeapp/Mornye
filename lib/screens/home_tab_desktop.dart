part of 'home_tab.dart';

/// Whether Home lays out for the Mornye style on a computer, where its own
/// blocks sit on the window background like the matched shelves.
bool _homeMornyeDesktop(BuildContext context) =>
    context.isMornye && isDesktopPlatform;

/// The widest a Mornye desktop list of rows grows on a wide pane.
const _homeDesktopRowsMaxWidth = 560.0;

/// The hairline between Mornye desktop rows.
Color _homeDesktopRule(ColorScheme scheme) =>
    scheme.onSurface.withValues(alpha: 0.15);

/// A flat row of a Mornye desktop list: a gray glyph, a 13 pt title, an
/// optional 11 pt gray line and [trailing]. A press dims it.
class _HomeDesktopRow extends StatelessWidget {
  const _HomeDesktopRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.footer,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// A glyph button at the row's end; without one a chevron marks the way.
  final Widget? trailing;

  /// Shown under the text, such as a progress track.
  final Widget? footer;
  final VoidCallback? onTap;

  /// Where the text starts, so the hairline under it starts there too.
  static const textStart = 28.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    final subtitle = this.subtitle;
    final footer = this.footer;
    final row = Row(
      children: [
        SizedBox(
          width: textStart,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppIcon.adaptive(
              icon,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: subtitle == null ? 9 : 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodyMedium?.copyWith(
                    fontSize: 13,
                    height: 16 / 13,
                    letterSpacing: 0,
                    color: scheme.onSurface,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.bodySmall?.copyWith(
                      fontSize: 11,
                      height: 14 / 11,
                      letterSpacing: 0,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (footer != null) ...[const SizedBox(height: 6), footer],
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        trailing ??
            (onTap == null
                ? const SizedBox.shrink()
                : SizedBox.square(
                    dimension: 28,
                    child: Center(
                      child: AppIcon.adaptive(
                        Icons.chevron_right,
                        size: 12,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                    ),
                  )),
      ],
    );
    return _HomeDesktopPress(onTap: onTap, child: row);
  }
}

/// [rows] under one another with a hairline between them, from the text's
/// edge, no wider than a readable list.
class _HomeDesktopRows extends StatelessWidget {
  const _HomeDesktopRows({required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final rule = _homeDesktopRule(Theme.of(context).colorScheme);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _homeDesktopRowsMaxWidth),
        child: Padding(
          // The glyphs line up with the section heading above.
          padding: const EdgeInsetsDirectional.only(start: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, row) in rows.indexed) ...[
                if (index > 0)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: _HomeDesktopRow.textStart,
                    ),
                    child: SizedBox(height: 1, child: ColoredBox(color: rule)),
                  ),
                row,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A press that dims [child], with the pointer cursor and no ink.
class _HomeDesktopPress extends StatefulWidget {
  const _HomeDesktopPress({required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  State<_HomeDesktopPress> createState() => _HomeDesktopPressState();
}

class _HomeDesktopPressState extends State<_HomeDesktopPress> {
  bool _pressed = false;

  void _press(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    if (onTap == null) return widget.child;
    return Semantics(
      container: true,
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _press(true),
          onTapUp: (_) => _press(false),
          onTapCancel: () => _press(false),
          onTap: onTap,
          child: Opacity(opacity: _pressed ? 0.5 : 1, child: widget.child),
        ),
      ),
    );
  }
}

/// A gray glyph without a fill, 28 pt to press, for a row's own action.
class _HomeDesktopGlyphButton extends StatelessWidget {
  const _HomeDesktopGlyphButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;

  /// Read by screen readers; the desktop shows no tooltip on such glyphs.
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => _HomeDesktopPress(
    onTap: onPressed,
    child: Semantics(
      label: label,
      child: SizedBox.square(
        dimension: 28,
        child: Center(
          child: AppIcon.adaptive(
            icon,
            size: 16,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ),
  );
}

/// A thin progress track for Mornye desktop rows and cards.
class _HomeDesktopProgress extends StatelessWidget {
  const _HomeDesktopProgress({required this.value, this.semanticsLabel});

  final double value;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppProgressIndicator.linear(
      value: value.clamp(0.0, 1.0),
      minHeight: 3,
      wavy: false,
      color: scheme.onSurfaceVariant,
      trackColor: scheme.onSurface.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(1.5),
      semanticsLabel: semanticsLabel,
    );
  }
}

/// A Mornye desktop page with nothing to show: a short centered gray title
/// and line, and the way on as a small capsule.
class _HomeDesktopEmpty extends StatelessWidget {
  const _HomeDesktopEmpty({
    required this.title,
    required this.message,
    required this.actionIcon,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String message;
  final IconData actionIcon;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: type.bodyMedium?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: type.bodySmall?.copyWith(
                fontSize: 13,
                letterSpacing: 0,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            HeaderFilledButton(
              icon: actionIcon,
              label: actionLabel,
              tonal: true,
              onPressed: onAction,
            ),
          ],
        ),
      ),
    );
  }
}
