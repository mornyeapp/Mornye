import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';

/// The Mornye desktop download list's measures, after the app's desktop
/// list rows (Up Next, the Songs table).
abstract final class DesktopDownloadLayout {
  /// Side gutter of the heading and rows, as the Songs table's.
  static const double gutter = 25;
  static const double rowHeight = 48;
  static const double cover = 34;
  static const double coverGap = 12;
  static const double glyphButton = 24;
  static const double moreButton = 28;
  static const double barHeight = 3;

  /// Width of the status column for a row [width] wide.
  static double statusWidth(double width) =>
      (width * 0.3).clamp(150.0, 300.0).toDouble();
}

/// The hairline between rows, as Up Next's.
Color desktopDownloadRuleColor(ColorScheme scheme) =>
    scheme.onSurface.withValues(alpha: 0.15);

/// A download of the Mornye desktop Downloads page: a 34 pt cover, the title
/// over the artist, a quiet status column, small glyph buttons and More
/// dots that take the accent while the pointer is on the row. A click runs
/// [onTap] and a right click or More opens the row's menu at a point.
class DesktopDownloadRow extends StatefulWidget {
  const DesktopDownloadRow({
    super.key,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.actions,
    required this.moreTooltip,
    required this.onMenu,
    this.mark,
    this.onTap,
    this.onLongPress,
  });

  final Widget cover;
  final String title;
  final Widget subtitle;

  /// The status column: progress, a waiting note or the error.
  final Widget? status;
  final List<Widget> actions;
  final String moreTooltip;
  final ValueChanged<Offset> onMenu;

  /// Before the title, for the item that plays.
  final Widget? mark;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<DesktopDownloadRow> createState() => _DesktopDownloadRowState();
}

class _DesktopDownloadRowState extends State<DesktopDownloadRow> {
  final _moreKey = GlobalKey();
  bool _hovered = false;

  void _openFromMore() {
    final box = _moreKey.currentContext?.findRenderObject();
    if (box is! RenderBox) return;
    widget.onMenu(box.localToGlobal(box.size.bottomLeft(Offset.zero)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    const textStart =
        DesktopDownloadLayout.gutter +
        DesktopDownloadLayout.cover +
        DesktopDownloadLayout.coverGap;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onSecondaryTapUp: (details) => widget.onMenu(details.globalPosition),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: DesktopDownloadLayout.rowHeight,
          ),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              // The rule runs from the text to the gutter, as Up Next's.
              PositionedDirectional(
                start: textStart,
                end: DesktopDownloadLayout.gutter,
                bottom: 0,
                height: 1,
                child: ColoredBox(color: desktopDownloadRuleColor(scheme)),
              ),
              LayoutBuilder(
                builder: (context, constraints) => Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: DesktopDownloadLayout.gutter,
                    end: DesktopDownloadLayout.gutter - 8,
                    top: 7,
                    bottom: 7,
                  ),
                  child: Row(
                    children: [
                      ClipPath(
                        clipper: const ShapeBorderClipper(
                          shape: MornyeSquircleBorder(4),
                        ),
                        child: SizedBox.square(
                          dimension: DesktopDownloadLayout.cover,
                          child: widget.cover,
                        ),
                      ),
                      const SizedBox(width: DesktopDownloadLayout.coverGap),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (widget.mark case final mark?) ...[
                                  mark,
                                  const SizedBox(width: 5),
                                ],
                                Flexible(
                                  child: Text(
                                    widget.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: type.bodyMedium?.copyWith(
                                      fontSize: 13,
                                      height: 16 / 13,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            DefaultTextStyle.merge(
                              style: TextStyle(
                                fontSize: 11,
                                height: 14 / 11,
                                color: scheme.onSurfaceVariant,
                              ),
                              child: widget.subtitle,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      SizedBox(
                        width: DesktopDownloadLayout.statusWidth(
                          constraints.maxWidth - textStart,
                        ),
                        child: widget.status,
                      ),
                      const SizedBox(width: 12),
                      for (final action in widget.actions) ...[
                        action,
                        const SizedBox(width: 2),
                      ],
                      IconButton(
                        key: _moreKey,
                        tooltip: widget.moreTooltip,
                        style: IconButton.styleFrom(
                          fixedSize: const Size.square(
                            DesktopDownloadLayout.moreButton,
                          ),
                          minimumSize: const Size.square(
                            DesktopDownloadLayout.moreButton,
                          ),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: _hovered
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                          overlayColor: Colors.transparent,
                        ),
                        icon: const Icon(CupertinoIcons.ellipsis, size: 17),
                        onPressed: _openFromMore,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small gray glyph button of a download row: no fill, no ripple, and a
/// press dims the glyph.
class DesktopDownloadGlyphButton extends StatelessWidget {
  const DesktopDownloadGlyphButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 18,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final gray = Theme.of(context).colorScheme.onSurfaceVariant;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: size),
      style:
          IconButton.styleFrom(
            fixedSize: const Size.square(DesktopDownloadLayout.glyphButton),
            minimumSize: const Size.square(DesktopDownloadLayout.glyphButton),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            splashFactory: NoSplash.splashFactory,
            animationDuration: Duration.zero,
          ).copyWith(
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.pressed)
                  ? gray.withValues(alpha: gray.a * 0.5)
                  : gray,
            ),
          ),
    );
  }
}

/// A download's quiet progress: a 3 pt accent bar on a faint track.
class DesktopDownloadBar extends StatelessWidget {
  const DesktopDownloadBar({super.key, required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(DesktopDownloadLayout.barHeight / 2),
      child: SizedBox(
        height: DesktopDownloadLayout.barHeight,
        child: ColoredBox(
          color: scheme.onSurface.withValues(alpha: 0.12),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: value.clamp(0.0, 1.0),
              heightFactor: 1,
              child: ColoredBox(color: scheme.primary),
            ),
          ),
        ),
      ),
    );
  }
}
