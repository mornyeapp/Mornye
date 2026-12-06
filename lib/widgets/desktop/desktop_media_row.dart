import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_download_row.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';

/// Measures of the Mornye desktop episode and chapter lists, after an
/// album page's rows and Up Next's.
abstract final class DesktopMediaRowLayout {
  /// An album page row; a row with a cover is Up Next's 48.
  static const double height = TrackTableLayout.albumRowHeight;
  static const double coverHeight = 48;

  /// The mark column before the title, as an album page's number, and the
  /// gap to the title.
  static const double mark = TrackTableLayout.albumNumber;
  static const double markGap = TrackTableLayout.albumTitleGap;

  /// The narrow mark gutter before a cover.
  static const double coverMark = 16;
  static const double cover = 34;
  static const double coverGap = 12;
  static const double glyph = 24;
  static const double more = TrackTableLayout.albumMore;
  static const double bar = 48;

  /// Where the title starts in a row with a cover or without.
  static double textStart({required bool cover}) => cover
      ? coverMark + DesktopMediaRowLayout.cover + coverGap
      : mark + markGap;
}

/// The page edge of such a list: an album list's under a detail header, or
/// the Downloads page's on a plain page.
double desktopMediaListInset(BuildContext context, {required bool detail}) =>
    wideListInset(context) +
    (detail ? TrackTableLayout.albumListInset : DesktopDownloadLayout.gutter);

/// A row of an episode or chapter list for Mornye on a computer: a mark
/// column (or a gutter and a 34 pt cover), a 13 pt title over an 11 pt gray
/// line, a gray figure and glyph buttons at the end, More dots that take
/// the accent under the pointer, and a hairline under the text. No hover
/// fill; a press dims it and a selected row fills with the accent.
class DesktopMediaRow extends StatefulWidget {
  const DesktopMediaRow({
    super.key,
    required this.title,
    this.mark,
    this.cover,
    this.subtitle,
    this.figure,
    this.actions,
    this.selected = false,
    this.rule = true,
    this.semanticLabel,
    this.moreTooltip,
    this.onTap,
    this.onLongPress,
    this.onMenu,
    this.minHeight,
  });

  final String title;

  /// Overrides the row's height, as a one-line chapter row's.
  final double? minHeight;

  /// Drawn in the mark column, or in the gutter before [cover].
  final Widget? mark;
  final Widget? cover;
  final Widget? subtitle;

  /// A gray figure before the actions, such as a length.
  final Widget? figure;

  /// The glyph buttons at the end, given whether the pointer is on the row.
  final List<Widget> Function(bool hovered)? actions;
  final bool selected;
  final bool rule;
  final String? semanticLabel;
  final String? moreTooltip;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Opens the row's menu at a point on screen; null shows no More.
  final ValueChanged<Offset>? onMenu;

  @override
  State<DesktopMediaRow> createState() => _DesktopMediaRowState();
}

class _DesktopMediaRowState extends State<DesktopMediaRow> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  void _press(bool value) {
    if (value != _pressed) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = widget.selected;
    final content = selected ? Colors.white : null;
    final hasCover = widget.cover != null;
    final onMenu = widget.onMenu;
    final family = theme.textTheme.bodyMedium?.fontFamily;
    final gray = TextStyle(
      fontFamily: family,
      fontSize: 11,
      height: 14 / 11,
      color: content ?? scheme.onSurfaceVariant,
    );
    final mark = widget.mark;
    final subtitle = widget.subtitle;
    final figure = widget.figure;
    final actions = widget.actions?.call(_hovered || _focused) ?? const [];
    final row = Row(
      children: [
        if (hasCover) ...[
          SizedBox(
            width: DesktopMediaRowLayout.coverMark,
            child: Align(alignment: Alignment.centerLeft, child: mark),
          ),
          ExcludeSemantics(
            child: ClipPath(
              clipper: const ShapeBorderClipper(shape: MornyeSquircleBorder(4)),
              child: SizedBox.square(
                dimension: DesktopMediaRowLayout.cover,
                child: widget.cover,
              ),
            ),
          ),
          const SizedBox(width: DesktopMediaRowLayout.coverGap),
        ] else ...[
          SizedBox(
            width: DesktopMediaRowLayout.mark,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: mark,
            ),
          ),
          const SizedBox(width: DesktopMediaRowLayout.markGap),
        ],
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 1),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: family,
                    fontSize: 13,
                    height: 16 / 13,
                    color: content ?? scheme.onSurface,
                  ),
                ),
                if (subtitle != null)
                  DefaultTextStyle(
                    style: gray,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: subtitle,
                  ),
              ],
            ),
          ),
        ),
        if (figure != null) ...[
          const SizedBox(width: 12),
          DefaultTextStyle(
            style: gray.copyWith(
              fontSize: 12,
              height: 15 / 12,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            child: IconTheme.merge(
              data: IconThemeData(color: content),
              child: figure,
            ),
          ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(width: 10),
          for (final action in actions) ...[action, const SizedBox(width: 2)],
        ],
        if (onMenu != null)
          Builder(
            builder: (buttonContext) => IconButton(
              tooltip:
                  widget.moreTooltip ??
                  MaterialLocalizations.of(context).showMenuTooltip,
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                fixedSize: const Size.square(DesktopMediaRowLayout.more),
                minimumSize: const Size.square(DesktopMediaRowLayout.more),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                overlayColor: Colors.transparent,
                foregroundColor:
                    content ??
                    (_hovered ? scheme.primary : scheme.onSurfaceVariant),
              ),
              icon: const Icon(CupertinoIcons.ellipsis, size: 17),
              onPressed: () => onMenu(
                contextMenuPositionBelow(buttonContext) ?? Offset.zero,
              ),
            ),
          ),
      ],
    );
    final textStart = DesktopMediaRowLayout.textStart(cover: hasCover);
    return Semantics(
      selected: selected,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: widget.onTap != null,
        mouseCursor: SystemMouseCursors.basic,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Listener(
            onPointerDown: (event) {
              if (event.buttons & kPrimaryButton != 0) _press(true);
            },
            onPointerUp: (_) => _press(false),
            onPointerCancel: (_) => _press(false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              onSecondaryTapUp: onMenu == null
                  ? null
                  : (details) => onMenu(details.globalPosition),
              child: Stack(
                children: [
                  if (widget.rule && !selected)
                    PositionedDirectional(
                      start: textStart,
                      end: 0,
                      bottom: 0,
                      height: 1,
                      child: ColoredBox(
                        color: scheme.onSurface.withValues(alpha: 0.15),
                      ),
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: selected
                          ? desktopRowSelectionColor(scheme, focused: true)
                          : null,
                      border: _focused
                          ? Border.all(color: scheme.primary, width: 2)
                          : null,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight:
                            widget.minHeight ??
                            (hasCover
                                ? DesktopMediaRowLayout.coverHeight
                                : DesktopMediaRowLayout.height),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Opacity(opacity: _pressed ? 0.6 : 1, child: row),
                      ),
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

/// A started item's progress as a short 3 pt accent bar on a faint track,
/// with [label] after it.
class DesktopMediaProgress extends StatelessWidget {
  const DesktopMediaProgress({
    super.key,
    required this.fraction,
    required this.label,
  });

  final double fraction;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Semantics(
        value: '${(fraction * 100).round()}%',
        child: SizedBox(
          width: DesktopMediaRowLayout.bar,
          child: DesktopDownloadBar(value: fraction.clamp(0.04, 1.0)),
        ),
      ),
      const SizedBox(width: 8),
      Text(label),
    ],
  );
}

/// The current item's speaker in a mark column, with waves while it plays,
/// as the song table's.
class DesktopMediaSpeaker extends StatelessWidget {
  const DesktopMediaSpeaker({super.key, required this.playing, this.color});

  final bool playing;
  final Color? color;

  @override
  Widget build(BuildContext context) => Icon(
    playing ? CupertinoIcons.speaker_2_fill : CupertinoIcons.speaker_fill,
    size: 13,
    color: color ?? Theme.of(context).colorScheme.onSurface,
  );
}

/// A 7 pt accent dot in a mark column, for an item not heard yet.
class DesktopMediaDot extends StatelessWidget {
  const DesktopMediaDot({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: SizedBox.square(
      dimension: 7,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          shape: BoxShape.circle,
        ),
      ),
    ),
  );
}
