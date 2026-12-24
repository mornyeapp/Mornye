import 'package:flutter/widgets.dart';

/// Keeps what [builder] made while [inputs] stay the same, so a list whose
/// page is built again for its own reasons, such as each pixel of a window
/// resize, leaves its mounted children alone.
///
/// [inputs] must hold everything [builder] passes on that can change; what
/// it reads when it is used, such as a callback of the current widget, need
/// not be there. The child is dropped with this widget.
class KeptBuilder<T> extends StatefulWidget {
  const KeptBuilder({
    super.key,
    required this.inputs,
    required this.builder,
    this.isSame,
  });

  final T inputs;
  final Widget Function() builder;

  /// Compares two [inputs]; null takes `==`.
  final bool Function(T a, T b)? isSame;

  @override
  State<KeptBuilder<T>> createState() => _KeptBuilderState<T>();
}

class _KeptBuilderState<T> extends State<KeptBuilder<T>> {
  Widget? _child;

  @override
  void didUpdateWidget(KeptBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final same =
        widget.isSame?.call(oldWidget.inputs, widget.inputs) ??
        oldWidget.inputs == widget.inputs;
    if (!same) _child = null;
  }

  @override
  Widget build(BuildContext context) => _child ??= widget.builder();
}
