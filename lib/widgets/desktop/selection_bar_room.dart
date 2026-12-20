import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/clear_of_bars.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';

/// The room a list leaves below its last item: [base], or on a computer
/// while [selecting], enough to bring the last item clear of the selection
/// bar that floats over the list.
class SelectionBarRoom extends StatefulWidget {
  const SelectionBarRoom({
    super.key,
    required this.selecting,
    required this.base,
    required this.builder,
  });

  final bool selecting;
  final double base;
  final Widget Function(BuildContext context, double room) builder;

  @override
  State<SelectionBarRoom> createState() => _SelectionBarRoomState();
}

class _SelectionBarRoomState extends State<SelectionBarRoom> {
  double _cover = 0;
  bool _armed = false;

  bool get _measures =>
      widget.selecting && isDesktopPlatform && !context.isMornye;

  // Measured after every frame while selecting: the bar arrives a frame or
  // two late and grows with its labels and the Interface size.
  void _measureSoon() {
    if (_armed) return;
    _armed = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _armed = false;
      _measure();
    });
  }

  void _measure() {
    if (!mounted || !_measures) return;
    _measureSoon();
    final top = SelectionOverlayHost.barTopOf(context);
    final box = context.findRenderObject();
    final viewport = box == null ? null : verticalViewportOf(box);
    if (top == null || viewport == null || !viewport.hasSize) return;
    final height = viewport.size.height;
    final barTop = viewport.globalToLocal(Offset(0, top)).dy;
    final cover = math.max(0.0, height - barTop) + context.tokens.gapSm;
    // Never less: the bar slides away under its More sheet and comes back.
    if (cover > _cover + 0.5) setState(() => _cover = cover);
  }

  @override
  Widget build(BuildContext context) {
    if (!_measures) {
      _cover = 0;
      return widget.builder(context, widget.base);
    }
    _measureSoon();
    return widget.builder(context, math.max(widget.base, _cover));
  }
}
