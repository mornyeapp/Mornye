import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart' show DeskButton;
import 'package:mornye/screens/recognition/desk/desk_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_actions.dart';

/// A name longer than this is cut.
const deskMostLines = 4;

/// A size of [sizes] at which [text] takes at most [lines] lines without a
/// broken word, and the least width that keeps as many lines, so that they
/// end up about as long as each other.
({double size, double width}) deskFit(
  BuildContext context,
  String text,
  List<double> sizes,
  TextStyle Function(double size) style,
  double room, {
  int lines = 2,
}) {
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  );
  var size = sizes.first;
  var count = 1;
  for (size in sizes) {
    painter
      ..text = TextSpan(text: text, style: style(size))
      ..layout(maxWidth: room);
    count = painter.computeLineMetrics().length;
    // The intrinsic width is that of the longest word.
    if (count <= lines && painter.minIntrinsicWidth <= room) break;
  }
  var least = math.min(room, painter.minIntrinsicWidth);
  var most = room;
  if (count > 1 && count <= deskMostLines) {
    while (most - least > 2) {
      final width = (least + most) / 2;
      painter.layout(maxWidth: width);
      painter.computeLineMetrics().length <= count
          ? most = width
          : least = width;
    }
  }
  painter.dispose();
  return (size: size, width: math.min(room, most + 2));
}

/// How wide a space between two words is in [style].
double deskSpace(BuildContext context, TextStyle style) {
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  );
  double width(String text) {
    painter
      ..text = TextSpan(text: text, style: style)
      ..layout();
    return painter.width;
  }

  final space = width('n n') - width('n') * 2;
  painter.dispose();
  return math.max(0, space);
}

/// The large type of the page.
TextStyle deskTitleStyle(BuildContext context, double size) =>
    Theme.of(context).textTheme.displaySmall!.copyWith(
      fontSize: size,
      height: 1.12,
      fontWeight: FontWeight.w700,
      letterSpacing: MediaQuery.textScalerOf(context).scale(size) * -.03,
    );

/// What the page says, and where to look for the microphone's switch.
class DeskWords extends StatelessWidget {
  const DeskWords({
    super.key,
    required this.layout,
    required this.title,
    required this.message,
    this.path,
  });

  final DeskLayout layout;
  final String title;
  final String? message;

  /// Names of the system's settings, with a › between them.
  final String? path;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = layout.type;
    final fit = deskFit(
      context,
      title,
      type.titles,
      (size) => deskTitleStyle(context, size),
      layout.titleWidth,
    );
    final style = TextStyle(
      fontSize: type.message,
      height: type.messageLine / type.message,
      color: scheme.onSurfaceVariant,
    );
    final message = this.message;
    final align = type.isNarrow ? TextAlign.center : TextAlign.start;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: type.isNarrow
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          liveRegion: true,
          child: SizedBox(
            width: fit.width,
            child: Text(
              title,
              textAlign: align,
              style: deskTitleStyle(
                context,
                fit.size,
              ).copyWith(color: scheme.onSurface),
            ),
          ),
        ),
        if (message != null) ...[
          SizedBox(height: type.gap),
          SizedBox(
            width: deskFit(
              context,
              message,
              [type.message],
              (_) => DefaultTextStyle.of(context).style.merge(style),
              layout.titleWidth,
            ).width,
            child: Text(message, textAlign: align, style: style),
          ),
        ],
        if (path case final path?) ...[
          const SizedBox(height: 8),
          Semantics(
            label: path,
            excludeSemantics: true,
            child: Wrap(
              alignment: type.isNarrow
                  ? WrapAlignment.center
                  : WrapAlignment.start,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              runSpacing: 2,
              children: [
                for (final (index, name) in path.split('›').indexed)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      if (index > 0)
                        AppIcon.adaptive(
                          Icons.chevron_right,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                      Flexible(
                        child: Text(
                          name.trim(),
                          style: style.copyWith(
                            fontSize: math.min(15, type.message),
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Which key does what a button does.
enum DeskKey {
  space('Space'),
  enter('Enter');

  const DeskKey(this.label);

  final String label;
}

/// A button of the page with the key that presses it.
class DeskAction extends StatelessWidget {
  const DeskAction({
    super.key,
    required this.action,
    required this.color,
    required this.ink,
    this.shortcut,
    this.showsKey = true,
    this.height = 44,
    this.width = 0,
    this.fills = false,
    this.dense = false,
  });

  final ExpressiveAction action;
  final Color color;
  final Color ink;
  final DeskKey? shortcut;

  /// Whether the key stands on the button, else in its tooltip.
  final bool showsKey;
  final double height;

  /// The least width.
  final double width;

  /// Whether it takes all the width there is.
  final bool fills;

  /// Less room at the sides, for two in a narrow column.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final big = height > 44;
    final shown = action.onTap == null ? ink.withValues(alpha: .5) : ink;
    final button = DeskButton(
      color: color,
      ink: shown,
      radius: BorderRadius.circular(height / 2),
      onPressed: action.onTap,
      label: action.label,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: height,
          minWidth: fills ? double.infinity : width,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: big
                ? 24
                : dense
                ? 12
                : 18,
            vertical: 6,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon.adaptive(action.icon, size: big ? 24 : 20),
              SizedBox(width: dense ? 8 : 10),
              Flexible(
                child: Text(
                  action.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: big
                        ? 16.5
                        : dense
                        ? 14
                        : 14.5,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (shortcut case final key? when showsKey) ...[
                const SizedBox(width: 12),
                _KeyCap(key.label, ink: shown),
              ],
            ],
          ),
        ),
      ),
    );
    final key = shortcut;
    if (key == null || showsKey) return button;
    return Tooltip(
      message: context.l10n.desktopShortcutTooltip(action.label, key.label),
      excludeFromSemantics: true,
      child: button,
    );
  }
}

/// A line of text that opens something, 12 wider at its start than it looks.
class DeskLink extends StatelessWidget {
  const DeskLink({
    super.key,
    required this.label,
    required this.color,
    required this.onPressed,
    this.height = 32,
    this.fontSize = 14.5,
    this.weight = FontWeight.w500,
  });

  final String label;
  final Color color;
  final VoidCallback onPressed;
  final double height;
  final double fontSize;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: color,
      minimumSize: Size(0, height),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 8, 4),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: Theme.of(context).textTheme.labelLarge!.copyWith(
        fontSize: fontSize,
        height: 1.3,
        fontWeight: weight,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        AppIcon.adaptive(Icons.chevron_right, size: 18, color: color),
      ],
    ),
  );
}

class _KeyCap extends StatelessWidget {
  const _KeyCap(this.label, {required this.ink});

  final String label;
  final Color ink;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: ink.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(7),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
      child: Text(
        label,
        maxLines: 1,
        style: const TextStyle(
          fontSize: 12.5,
          height: 1.2,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// Puts words over a line and buttons under it, or one block around it.
/// Whatever has no room there moves up, and scrolls once nothing helps.
class DeskColumn extends StatelessWidget {
  const DeskColumn({
    super.key,
    required this.layout,
    required this.top,
    required this.foot,
    required this.line,
    this.under,
    required this.children,
  });

  final DeskLayout layout;
  final double top;
  final double foot;

  /// Where the first child ends, or its middle when it stands alone.
  final double line;

  /// Where the second child begins, null for one that stands alone.
  final double? under;
  final List<Widget> children;

  /// Room at the sides for what a button draws around itself.
  static const _side = 16.0;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    top: top,
    height: math.max(0, foot - top),
    start: layout.textStart - _side,
    width: math.max(layout.textWidth, layout.titleWidth) + _side * 2,
    child: SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.symmetric(horizontal: _side),
      child: _Anchored(
        room: math.max(0, foot - top),
        line: line - top,
        under: under == null ? null : under! - top,
        centered: layout.isNarrow,
        rtl: layout.rtl,
        children: children,
      ),
    ),
  );
}

class _Anchored extends MultiChildRenderObjectWidget {
  const _Anchored({
    required this.room,
    required this.line,
    required this.under,
    required this.centered,
    required this.rtl,
    required super.children,
  });

  final double room;
  final double line;
  final double? under;
  final bool centered;
  final bool rtl;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAnchored()..widget = this;

  @override
  void updateRenderObject(BuildContext context, _RenderAnchored renderObject) =>
      renderObject
        ..widget = this
        ..markNeedsLayout();
}

class _AnchoredData extends ContainerBoxParentData<RenderBox> {}

class _RenderAnchored extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _AnchoredData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _AnchoredData> {
  late _Anchored widget;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _AnchoredData) {
      child.parentData = _AnchoredData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final first = firstChild!;
    first.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
    final second = childAfter(first);
    second?.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
    final under = widget.under;
    final gap = under == null ? 0.0 : under - widget.line;
    final height = first.size.height + gap + (second?.size.height ?? 0);
    final wanted = under == null
        ? widget.line - height / 2
        : widget.line - first.size.height;
    final top = math.max(0.0, math.min(wanted, widget.room - height));
    double x(RenderBox child) => widget.centered
        ? (width - child.size.width) / 2
        : widget.rtl
        ? width - child.size.width
        : 0;
    (first.parentData! as _AnchoredData).offset = Offset(x(first), top);
    if (second != null) {
      (second.parentData! as _AnchoredData).offset = Offset(
        x(second),
        top + first.size.height + gap,
      );
    }
    size = constraints.constrain(
      Size(width, math.max(widget.room, top + height)),
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
