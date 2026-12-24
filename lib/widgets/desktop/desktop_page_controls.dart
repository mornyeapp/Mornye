import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';

// Small controls for Mornye pages on a computer that the reference app has
// no page for: 13 pt text, 11 pt notes, no fills, and a press that dims.

/// The side margin of such a page, as Home's columns.
const double desktopPageEdge = 34;

/// A 1 pt rule in the hairline color.
class DesktopHairline extends StatelessWidget {
  const DesktopHairline({super.key, this.indent = 0});

  final double indent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.only(start: indent),
    child: SizedBox(
      height: 1,
      width: double.infinity,
      child: ColoredBox(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.15),
      ),
    ),
  );
}

/// A gray glyph with no background that dims while pressed.
class DesktopGlyphButton extends StatelessWidget {
  const DesktopGlyphButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.size = 24,
    this.glyphSize = 15,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final double size;
  final double glyphSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      enabled: onPressed != null,
      excludeSemantics: true,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: Size.square(size),
        pressedOpacity: 0.4,
        onPressed: onPressed,
        child: AppIcon.adaptive(
          icon,
          size: glyphSize,
          color: onPressed == null
              ? colors.onSurface.withValues(alpha: 0.25)
              : color ?? colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A 13 pt text button with no frame, such as a red destructive action.
class DesktopTextAction extends StatelessWidget {
  const DesktopTextAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.color,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 22),
      pressedOpacity: 0.4,
      onPressed: onPressed,
      child: Text(
        label,
        style: TextStyle(
          fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
          fontSize: 13,
          color: (color ?? colors.primary).withValues(
            alpha: onPressed == null ? 0.4 : 1,
          ),
        ),
      ),
    );
  }
}

/// A 16 pt checkbox with its 13 pt title and an 11 pt note under it; a click
/// anywhere on it toggles, and Space toggles it while focused. With no
/// [title] it is the bare box, named by [semanticLabel].
class DesktopCheckRow extends StatefulWidget {
  const DesktopCheckRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.note,
    this.titleTrailing,
    this.semanticLabel,
  });

  final String? title;
  final String? note;
  final Widget? titleTrailing;
  final String? semanticLabel;
  final bool value;

  /// Null shows the row disabled.
  final ValueChanged<bool>? onChanged;

  @override
  State<DesktopCheckRow> createState() => _DesktopCheckRowState();
}

class _DesktopCheckRowState extends State<DesktopCheckRow> {
  bool _held = false;
  bool _focused = false;

  void _hold(bool held) {
    if (_held != held) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    final onChanged = widget.onChanged;
    final enabled = onChanged != null;
    final value = widget.value;
    final base = value
        ? colors.primary
        : light
        ? Colors.white
        : colors.onSurface.withValues(alpha: 0.1);
    final fill = _held
        ? Color.alphaBlend(colors.onSurface.withValues(alpha: 0.1), base)
        : base;
    final text = TextStyle(
      fontFamily: theme.textTheme.bodyMedium?.fontFamily,
      fontSize: 13,
      height: 16 / 13,
      color: colors.onSurface,
    );
    final note = widget.note;
    final title = widget.title;
    final titleTrailing = widget.titleTrailing;
    void toggle() => onChanged?.call(!value);
    return MergeSemantics(
      child: Semantics(
        checked: value,
        enabled: enabled,
        label: widget.semanticLabel,
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: FocusableActionDetector(
            enabled: enabled,
            mouseCursor: SystemMouseCursors.basic,
            onShowFocusHighlight: (focused) =>
                setState(() => _focused = focused),
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  toggle();
                  return null;
                },
              ),
            },
            child: Listener(
              onPointerDown: (event) {
                if (enabled && event.buttons & kPrimaryButton != 0) {
                  _hold(true);
                }
              },
              onPointerUp: (_) => _hold(false),
              onPointerCancel: (_) => _hold(false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: enabled ? toggle : null,
                child: Row(
                  mainAxisSize: title == null
                      ? MainAxisSize.min
                      : MainAxisSize.max,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: BorderRadius.circular(4),
                        boxShadow: _focused
                            ? [
                                BoxShadow(
                                  color: colors.primary.withValues(alpha: 0.5),
                                  spreadRadius: 3,
                                ),
                              ]
                            : light && !value
                            ? const [
                                BoxShadow(
                                  color: Color(0x2E000000),
                                  spreadRadius: 0.5,
                                ),
                              ]
                            : null,
                      ),
                      child: SizedBox.square(
                        dimension: 16,
                        child: value
                            ? const Icon(
                                CupertinoIcons.checkmark_alt,
                                size: 14,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                    if (title != null) ...[
                      const SizedBox(width: 7),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(child: Text(title, style: text)),
                                if (titleTrailing != null) ...[
                                  const SizedBox(width: 6),
                                  titleTrailing,
                                ],
                              ],
                            ),
                            if (note != null && note.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                note,
                                style: text.copyWith(
                                  fontSize: 11,
                                  height: 14 / 11,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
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

/// One entry of a ranked list: a gray rank, a 34 pt cover, a 13 pt title
/// over an 11 pt gray line, an optional gray figure at the end, and a rule
/// under the text as on Up Next's rows.
class DesktopRankRow extends StatelessWidget {
  const DesktopRankRow({
    super.key,
    required this.rank,
    required this.artwork,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.round = false,
    this.rule = true,
    this.onTap,
  });

  static const height = 48.0;
  static const _rankWidth = 22.0;
  static const _cover = 34.0;

  /// Where the title starts, past the rank and the cover.
  static const textStart = _rankWidth + 8 + _cover + 12;

  final int rank;
  final Widget artwork;
  final String title;
  final String subtitle;
  final String? trailing;

  /// A round cover for a person, a squircle for a song.
  final bool round;
  final bool rule;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (onTap case final onTap?) {
      return Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: _row(context),
        ),
      );
    }
    return _row(context);
  }

  Widget _row(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final family = theme.textTheme.bodyMedium?.fontFamily;
    final gray = TextStyle(
      fontFamily: family,
      fontSize: 12,
      color: colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final trailing = this.trailing;
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          if (rule)
            const PositionedDirectional(
              start: textStart,
              end: 0,
              bottom: 0,
              child: DesktopHairline(),
            ),
          Row(
            children: [
              SizedBox(
                width: _rankWidth,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.end,
                  style: gray.copyWith(fontSize: 13),
                ),
              ),
              const SizedBox(width: 8),
              ExcludeSemantics(
                child: ClipPath(
                  clipper: ShapeBorderClipper(
                    shape: round
                        ? const CircleBorder()
                        : const MornyeSquircleBorder(4),
                  ),
                  child: SizedBox.square(dimension: _cover, child: artwork),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: family,
                          fontSize: 13,
                          height: 16 / 13,
                          color: colors.onSurface,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: gray.copyWith(fontSize: 11, height: 14 / 11),
                      ),
                    ],
                  ),
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 12),
                Text(trailing, style: gray),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
