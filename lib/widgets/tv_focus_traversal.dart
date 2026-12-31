import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EButtonGroup;

/// The text field [node] types into, if it is one.
EditableTextState? tvTextFieldOf(FocusNode? node) =>
    node?.context?.findAncestorStateOfType<EditableTextState>();

/// The first of [nodes], innermost first, that takes focus itself or holds
/// a page's.
FocusNode? tvItemOf(Iterable<FocusNode> nodes) => nodes
    .where(
      (node) =>
          node is FocusScopeNode || node.canRequestFocus && !node.skipTraversal,
    )
    .firstOrNull;

/// Where a remote starts among [nodes] when their page names no place: the
/// first control as the page is read. A lone icon, such as back or clear,
/// only counts when nothing larger is in sight.
FocusNode? tvStartOf(Iterable<FocusNode> nodes) {
  FocusNode? start;
  for (final node in nodes) {
    final box = node.context?.findRenderObject();
    if (node is FocusScopeNode ||
        box is! RenderBox ||
        !box.hasSize ||
        _measures(node) ||
        tvTextFieldOf(node) != null) {
      continue;
    }
    if (start == null || _startsBefore(node, start)) start = node;
  }
  return start;
}

/// Whether [node] is in the unseen copy of its buttons that a labelled
/// button group lays out to measure them.
bool _measures(FocusNode node) {
  var (unseen, measures) = (false, false);
  node.context?.visitAncestorElements((element) {
    final widget = element.widget;
    if (widget is M3EButtonGroup) {
      measures = unseen;
      return false;
    }
    if (widget is Opacity && widget.opacity == 0) unseen = true;
    return widget is! Scrollable;
  });
  return measures;
}

bool _startsBefore(FocusNode a, FocusNode b) {
  int rank(FocusNode node) => !_inSight(node)
      ? 2
      : node.size.longestSide <= 56
      ? 1
      : 0;
  final (rankA, rankB) = (rank(a), rank(b));
  if (rankA != rankB) return rankA < rankB;
  final (rectA, rectB) = (a.rect, b.rect);
  // Controls of one row may differ a little in height.
  return (rectA.top - rectB.top).abs() > 16
      ? rectA.top < rectB.top
      : rectA.left < rectB.left;
}

/// Whether the list around [node], if any, shows it.
bool _inSight(FocusNode node) {
  final view = node.context
      ?.findAncestorStateOfType<ScrollableState>()
      ?.context
      .findRenderObject();
  return view is! RenderBox ||
      !view.hasSize ||
      MatrixUtils.transformRect(
        view.getTransformTo(null),
        Offset.zero & view.size,
      ).overlaps(node.rect);
}

/// Whether [context] is part of an item a remote already selects.
bool tvInsideItem(BuildContext context) {
  final node = Focus.maybeOf(context, createDependency: false);
  if (node == null) return false;
  final item = tvItemOf([node, ...node.ancestors]);
  return item != null && item is! FocusScopeNode;
}

/// Moves a remote's focus. The framework's own way out of a page also weighs
/// that page and the pages it covers, and can hand the focus straight back.
class TvFocusTraversalPolicy extends ReadingOrderTraversalPolicy {
  TvFocusTraversalPolicy() : super(requestFocusCallback: _requestFocus);

  static void _requestFocus(
    FocusNode node, {
    ScrollPositionAlignmentPolicy? alignmentPolicy,
    double? alignment,
    Duration? duration,
    Curve? curve,
  }) {
    final target = _uncovered(node);
    // The on-screen keyboard takes the arrows, so passing a field must not
    // open it. OK does. A field that has to place its caret on focus would
    // open it too, so the caret is placed before.
    final field = tvTextFieldOf(target);
    if (field != null && !field.textEditingValue.selection.isValid) {
      field.widget.controller.selection = TextSelection.collapsed(
        offset: field.textEditingValue.text.length,
      );
    }
    FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
      target,
      alignmentPolicy: alignmentPolicy,
      alignment: alignment,
      duration: duration,
      curve: curve,
    );
    if (field != null) target.consumeKeyboardToken();
  }

  /// The covered page that holds [node], if one does. Only the scope of a
  /// navigator's top page takes part in traversal.
  static FocusScopeNode? _coveredPageOf(FocusNode node) => node.ancestors
      .whereType<FocusScopeNode>()
      .where((scope) => scope.skipTraversal)
      .firstOrNull;

  /// [node], or an item of the page on top when another page covers it.
  static FocusNode _uncovered(FocusNode node) {
    final covered = _coveredPageOf(node);
    final context = covered?.context;
    if (covered == null || context == null) return node;
    final navigator = Navigator.maybeOf(context);
    for (final scope
        in covered.enclosingScope?.traversalDescendants
                .whereType<FocusScopeNode>() ??
            const <FocusScopeNode>[]) {
      final context = scope.context;
      if (context == null || Navigator.maybeOf(context) != navigator) continue;
      FocusNode? target = scope;
      while (target is FocusScopeNode) {
        target = target.focusedChild ?? _items(target).firstOrNull;
      }
      if (target != null) return target;
    }
    return node;
  }

  static Iterable<FocusNode> _items(FocusScopeNode scope) => scope
      .traversalDescendants
      .where((node) => node is! FocusScopeNode && _coveredPageOf(node) == null);

  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    final page = currentNode.nearestScope!;
    for (final node in page.traversalDescendants.where(_measures).toList()) {
      node.skipTraversal = true;
    }
    final edge = page.directionalTraversalEdgeBehavior;
    // Inside the page the framework decides, outside it this policy does.
    page.directionalTraversalEdgeBehavior = TraversalEdgeBehavior.stop;
    try {
      if (super.inDirection(currentNode, direction)) return true;
    } finally {
      page.directionalTraversalEdgeBehavior = edge;
    }
    var scope = page;
    while (scope.directionalTraversalEdgeBehavior ==
        TraversalEdgeBehavior.parentScope) {
      final around = scope.enclosingScope;
      if (around == null || around == FocusManager.instance.rootScope) break;
      final target = _nearest(
        currentNode.rect,
        _items(around).where((node) => !node.ancestors.contains(page)),
        direction,
      );
      if (target != null) {
        invalidateScopeData(page);
        invalidateScopeData(around);
        requestFocusCallback(
          target,
          alignmentPolicy: switch (direction) {
            TraversalDirection.up || TraversalDirection.left =>
              ScrollPositionAlignmentPolicy.keepVisibleAtStart,
            TraversalDirection.down || TraversalDirection.right =>
              ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          },
        );
        return true;
      }
      scope = around;
    }
    return false;
  }

  /// The item closest to [from] in [direction]: one straight ahead first,
  /// then the one least far to the side.
  static FocusNode? _nearest(
    Rect from,
    Iterable<FocusNode> nodes,
    TraversalDirection direction,
  ) {
    FocusNode? nearest;
    var (nearestAside, nearestAhead) = (double.infinity, double.infinity);
    for (final node in nodes) {
      final rect = node.rect;
      final ahead = switch (direction) {
        TraversalDirection.up => from.top - rect.center.dy,
        TraversalDirection.down => rect.center.dy - from.bottom,
        TraversalDirection.left => from.left - rect.center.dx,
        TraversalDirection.right => rect.center.dx - from.right,
      };
      if (ahead < 0) continue;
      final gap = switch (direction) {
        TraversalDirection.up || TraversalDirection.down => math.max(
          rect.left - from.right,
          from.left - rect.right,
        ),
        TraversalDirection.left || TraversalDirection.right => math.max(
          rect.top - from.bottom,
          from.top - rect.bottom,
        ),
      };
      final aside = math.max(0.0, gap);
      if (aside < nearestAside ||
          aside == nearestAside && ahead < nearestAhead) {
        nearest = node;
        (nearestAside, nearestAhead) = (aside, ahead);
      }
    }
    return nearest;
  }
}
