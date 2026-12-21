import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// A title with a small mark such as a Beta badge: beside it while every
/// word still fits there, else under it, so no word breaks in two.
class SettingsTitleLine extends MultiChildRenderObjectWidget {
  SettingsTitleLine({
    super.key,
    required Widget title,
    required Widget trailing,
    this.gap = 8,
    this.runGap = 4,
  }) : super(children: [title, trailing]);

  /// Space between the title and the mark on one line.
  final double gap;

  /// Space between the title and the mark under it.
  final double runGap;

  @override
  RenderSettingsTitleLine createRenderObject(BuildContext context) =>
      RenderSettingsTitleLine(
        gap: gap,
        runGap: runGap,
        textDirection: Directionality.of(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSettingsTitleLine renderObject,
  ) {
    renderObject
      ..gap = gap
      ..runGap = runGap
      ..textDirection = Directionality.of(context);
  }
}

class _TitleLineParentData extends ContainerBoxParentData<RenderBox> {}

/// Lays out [SettingsTitleLine]: as a row that shrinks the title, or with
/// the mark under the title once the title's longest word would not fit.
class RenderSettingsTitleLine extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TitleLineParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TitleLineParentData> {
  RenderSettingsTitleLine({
    required double gap,
    required double runGap,
    required TextDirection textDirection,
  }) : _gap = gap,
       _runGap = runGap,
       _textDirection = textDirection;

  double _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  double _runGap;
  set runGap(double value) {
    if (_runGap == value) return;
    _runGap = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  /// Whether the mark sat on the title's line at the last layout.
  bool get inline => _inline;
  bool _inline = true;

  RenderBox get _title => firstChild!;
  RenderBox get _trailing => childAfter(firstChild!)!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TitleLineParentData) {
      child.parentData = _TitleLineParentData();
    }
  }

  /// The title's width beside a mark [trailingWidth] wide, or null when
  /// its longest word would not fit there.
  double? _beside(double maxWidth, double trailingWidth) {
    final beside = maxWidth - _gap - trailingWidth;
    if (beside <= 0) return null;
    return _title.getMinIntrinsicWidth(double.infinity) <= beside
        ? beside
        : null;
  }

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _title.getMinIntrinsicWidth(double.infinity),
    _trailing.getMinIntrinsicWidth(double.infinity),
  );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _title.getMaxIntrinsicWidth(double.infinity) +
      _gap +
      _trailing.getMaxIntrinsicWidth(double.infinity);

  double _intrinsicHeight(double width) {
    final trailingWidth = _trailing.getMaxIntrinsicWidth(double.infinity);
    final trailingHeight = _trailing.getMaxIntrinsicHeight(trailingWidth);
    final beside = _beside(width, trailingWidth);
    if (beside != null) {
      return math.max(_title.getMaxIntrinsicHeight(beside), trailingHeight);
    }
    return _title.getMaxIntrinsicHeight(width) + _runGap + trailingHeight;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _intrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _intrinsicHeight(width);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final trailing = _trailing.getDryLayout(
      BoxConstraints(maxWidth: constraints.maxWidth),
    );
    final beside = _beside(constraints.maxWidth, trailing.width);
    if (beside != null) {
      final title = _title.getDryLayout(BoxConstraints(maxWidth: beside));
      return constraints.constrain(
        Size(
          title.width + _gap + trailing.width,
          math.max(title.height, trailing.height),
        ),
      );
    }
    final title = _title.getDryLayout(
      BoxConstraints(maxWidth: constraints.maxWidth),
    );
    return constraints.constrain(
      Size(
        math.max(title.width, trailing.width),
        title.height + _runGap + trailing.height,
      ),
    );
  }

  @override
  void performLayout() {
    final title = _title;
    final trailing = _trailing;
    trailing.layout(
      BoxConstraints(maxWidth: constraints.maxWidth),
      parentUsesSize: true,
    );
    final beside = _beside(constraints.maxWidth, trailing.size.width);
    _inline = beside != null;
    final Offset titleAt;
    final Offset trailingAt;
    if (beside != null) {
      // As a Row: the title shrinks, both centre on the taller one.
      title.layout(BoxConstraints(maxWidth: beside), parentUsesSize: true);
      final height = math.max(title.size.height, trailing.size.height);
      size = constraints.constrain(
        Size(title.size.width + _gap + trailing.size.width, height),
      );
      titleAt = Offset(0, (height - title.size.height) / 2);
      trailingAt = Offset(
        title.size.width + _gap,
        (height - trailing.size.height) / 2,
      );
    } else {
      title.layout(
        BoxConstraints(maxWidth: constraints.maxWidth),
        parentUsesSize: true,
      );
      size = constraints.constrain(
        Size(
          math.max(title.size.width, trailing.size.width),
          title.size.height + _runGap + trailing.size.height,
        ),
      );
      titleAt = Offset.zero;
      trailingAt = Offset(0, title.size.height + _runGap);
    }
    final rtl = _textDirection == TextDirection.rtl;
    (title.parentData! as _TitleLineParentData).offset = rtl
        ? Offset(size.width - titleAt.dx - title.size.width, titleAt.dy)
        : titleAt;
    (trailing.parentData! as _TitleLineParentData).offset = rtl
        ? Offset(
            size.width - trailingAt.dx - trailing.size.width,
            trailingAt.dy,
          )
        : trailingAt;
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
