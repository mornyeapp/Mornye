import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// Mounts [child] without letting it take keyboard focus.
///
/// `M3EButtonGroup` autofocuses its first enabled segment. On desktop that
/// moves focus off the app's idle node, so Space presses the segment instead
/// of toggling playback. The descendants stay unfocusable until the
/// autofocus pass of the mounting frame has run; after that, Tab and
/// clicks reach them as usual.
///
/// The group also lays out invisible copies of its segments to measure
/// them; on a computer Tab passes over those copies.
class SkipAutofocus extends StatefulWidget {
  const SkipAutofocus({super.key, required this.child});

  final Widget child;

  @override
  State<SkipAutofocus> createState() => _SkipAutofocusState();
}

class _SkipAutofocusState extends State<SkipAutofocus> {
  var _focusable = false;
  final _node = FocusNode(debugLabel: 'SkipAutofocus');

  @override
  void initState() {
    super.initState();
    // Autofocus applies in a microtask the mounting frame's build queues. A
    // microtask queued after that frame runs after it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (mounted) setState(() => _focusable = true);
      });
    });
    if (isDesktopPlatform) FocusManager.instance.addListener(_skipHidden);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_skipHidden);
    _node.dispose();
    super.dispose();
  }

  /// Moves focus on, the way Tab went, when it lands on a hidden copy.
  void _skipHidden() {
    final primary = FocusManager.instance.primaryFocus;
    final context = primary?.context;
    if (primary == null || context == null) return;
    if (!primary.ancestors.contains(_node) || !insideInvisibleCopy(context)) {
      return;
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      primary.previousFocus();
    } else {
      primary.nextFocus();
    }
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    canRequestFocus: false,
    skipTraversal: true,
    descendantsAreFocusable: _focusable,
    child: widget.child,
  );
}

/// Whether [context] sits in a fully transparent copy, such as a control
/// laid out only to be measured.
bool insideInvisibleCopy(BuildContext context) {
  var hidden = false;
  var depth = 0;
  context.visitAncestorElements((element) {
    final widget = element.widget;
    hidden = widget is Opacity && widget.opacity == 0;
    // A button's own focus sits deep in its tree.
    return !hidden && ++depth < 160;
  });
  return hidden;
}
