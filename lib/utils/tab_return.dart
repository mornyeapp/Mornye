import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mornye/theme/app_motion.dart';

/// Takes a tab back, as picking its destination again does: from an open
/// page to the tab's first page, and from there to the top of that page.
/// A page that asks before it closes, such as an editor, still asks. False
/// when the tab was there already.
bool returnTab(NavigatorState navigator) {
  Route<dynamic>? top;
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  bool asks(Route<dynamic>? route) =>
      route?.popDisposition == RoutePopDisposition.doNotPop;
  if (navigator.canPop()) {
    if (asks(top)) {
      unawaited(navigator.maybePop());
    } else {
      navigator.popUntil((route) => route.isFirst || asks(route));
    }
    return true;
  }
  final page = switch (top) {
    final ModalRoute<dynamic> route => route.subtreeContext,
    _ => null,
  };
  return page != null && scrollPageToTop(page);
}

/// How far from the top a long way back starts to glide. Within a list's
/// cache, so no row in between is built.
const _glide = 240.0;

/// Brings the page of [context] back to its start: the whole way from near
/// it, the last stretch from further down. False when it was there.
bool scrollPageToTop(BuildContext context) {
  final page = _pageScroll(context);
  if (page == null) return false;
  final position = page.position;
  // A pinned header and its list scroll as one page.
  final lists = [
    for (final list
        in page.context
                .findAncestorStateOfType<NestedScrollViewState>()
                ?.innerController
                .positions ??
            const <ScrollPosition>[])
      if (list.hasContentDimensions) list,
  ];
  final start = position.minScrollExtent;
  if (position.pixels <= start &&
      lists.every((list) => list.pixels <= list.minScrollExtent)) {
    return false;
  }
  final motion = AppMotion.surface(context);
  final still = motion.duration == Duration.zero;
  for (final list in lists.isEmpty ? [position] : lists) {
    if (still) {
      list.jumpTo(list.minScrollExtent);
    } else if (list.pixels > list.viewportDimension * 1.5) {
      list.jumpTo(list.minScrollExtent + _glide);
    }
  }
  if (still) {
    position.jumpTo(start);
  } else {
    unawaited(
      position.animateTo(start, duration: motion.duration, curve: motion.curve),
    );
  }
  return true;
}

/// The outermost vertical list that fills the page of [context].
ScrollableState? _pageScroll(BuildContext context) {
  final page = context.findRenderObject();
  if (page is! RenderBox || !page.hasSize) return null;
  ScrollableState? found;
  void visit(Element element) {
    if (found != null) return;
    if (element.widget case Offstage(offstage: true)) return;
    if (element case StatefulElement(state: final ScrollableState state)) {
      final position = state.position;
      final box = element.findRenderObject();
      if (position.axis == Axis.vertical &&
          position.hasContentDimensions &&
          TickerMode.getValuesNotifier(element).value.enabled &&
          box is RenderBox &&
          box.hasSize &&
          box.size.height > page.size.height / 2) {
        found = state;
        return;
      }
    }
    element.visitChildElements(visit);
  }

  context.visitChildElements(visit);
  return found;
}
