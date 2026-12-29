import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/song_mixer/mixer_pane.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';
import 'package:mornye/widgets/song_mixer/mixer_style.dart';

/// A cover over its title, which give their place to the mixer: the cover
/// shrinks into the corner, with the song's name beside it, and nothing
/// around them moves.
class SongMixerStage extends StatelessWidget {
  const SongMixerStage({
    super.key,
    required this.mediaItem,
    required this.colorScheme,
    required this.side,
    required this.gap,
    required this.cover,
    required this.title,
    this.centered = false,
    this.inset = 0,
    this.top = 0,
  });

  /// Null where there is no mixer to open.
  final MediaItem? mediaItem;
  final ColorScheme colorScheme;

  /// The cover's side, where the height allows it.
  final double side;

  /// The air between the cover and the title.
  final double gap;

  /// The cover, as the mixer is [open] from 0 to 1.
  final Widget Function(double open) cover;
  final Widget title;

  /// Whether a cover narrower than the column stands in its middle.
  final bool centered;

  /// What the mixer leaves free at both sides of the column.
  final double inset;

  /// What it leaves free over itself, under the page's own buttons.
  final double top;

  @override
  Widget build(BuildContext context) => SongMixerMotion(
    builder: (context, open) => _StageBox(
      open: open,
      side: side,
      gap: gap,
      centered: centered,
      inset: inset,
      top: top,
      direction: Directionality.of(context),
      thumbFor: (height) => SongMixerPane.thumbFor(context, height),
      children: [
        cover(open),
        SongMixerLeaving(open: open, child: title),
        if (open > 0)
          SongMixerPane(
            open: open,
            colorScheme: colorScheme,
            heading: mediaItem,
          ),
      ],
    ),
  );
}

/// What makes way for the mixer without moving.
class SongMixerLeaving extends StatelessWidget {
  const SongMixerLeaving({super.key, required this.open, required this.child});

  final double open;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: open > 0,
    child: ExcludeFocus(
      excluding: open > 0,
      child: ExcludeSemantics(
        excluding: open > 0,
        child: Opacity(opacity: 1 - mixerRamp(open, 0, 0.3), child: child),
      ),
    ),
  );
}

class _StageBox extends MultiChildRenderObjectWidget {
  const _StageBox({
    required this.open,
    required this.side,
    required this.gap,
    required this.centered,
    required this.inset,
    required this.top,
    required this.direction,
    required this.thumbFor,
    required super.children,
  });

  final double open;
  final double side;
  final double gap;
  final bool centered;
  final double inset;
  final double top;
  final TextDirection direction;
  final double Function(double height) thumbFor;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderStage()..update(this);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderStage).update(this);
}

class _StageParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderStage extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StageParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StageParentData> {
  late _StageBox _box;

  void update(_StageBox box) {
    _box = box;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StageParentData) {
      child.parentData = _StageParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final cover = firstChild!;
    final title = childAfter(cover)!;
    final mixer = childAfter(title);
    title.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final below = _box.gap + title.size.height;
    final side = math.max(
      0.0,
      math.min(math.min(_box.side, width), constraints.maxHeight - below),
    );
    size = constraints.constrain(Size(width, side + below));
    void place(RenderBox child, double start, double top, double childWidth) =>
        (child.parentData! as _StageParentData).offset = Offset(
          _box.direction == TextDirection.ltr
              ? start
              : width - start - childWidth,
          top,
        );
    place(title, 0, side + _box.gap, width);
    final start = _box.centered ? (width - side) / 2 : 0.0;
    if (mixer == null) {
      cover.layout(BoxConstraints.tight(Size.square(side)));
      place(cover, start, 0, side);
      return;
    }
    final height = math.max(0.0, size.height - _box.top);
    mixer.layout(BoxConstraints.tight(Size(width - 2 * _box.inset, height)));
    place(mixer, _box.inset, size.height - height, width - 2 * _box.inset);
    final now = math.max(
      0.0,
      lerpDouble(side, _box.thumbFor(height), _box.open)!,
    );
    cover.layout(BoxConstraints.tight(Size.square(now)));
    final top = (size.height - height) * _box.open;
    place(cover, lerpDouble(start, _box.inset, _box.open)!, top, now);
  }

  // The cover travels over the sliders as they come in.
  @override
  void paint(PaintingContext context, Offset offset) {
    final cover = firstChild!;
    for (var child = childAfter(cover); child != null;) {
      final data = child.parentData! as _StageParentData;
      context.paintChild(child, data.offset + offset);
      child = data.nextSibling;
    }
    context.paintChild(
      cover,
      (cover.parentData! as _StageParentData).offset + offset,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
