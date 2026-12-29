import 'package:flutter/widgets.dart';

/// The words, font and colours of a profile number stay with its painter.
/// The waves underneath move, but only a change of size needs new text layout.
abstract class ProfileLabelPainter extends CustomPainter {
  ProfileLabelPainter({required super.repaint});

  final _lines = <num, ({double size, TextPainter line})>{};
  int _listeners = 0;

  /// One slot per face of a goal or position in a year. Replacing the old
  /// size bounds the cache even while the window is being resized.
  TextPainter lineAt(num slot, double size, TextPainter Function() layout) {
    final old = _lines[slot];
    if (old != null && old.size == size) return old.line;
    old?.line.dispose();
    final line = layout();
    _lines[slot] = (size: size, line: line);
    return line;
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _listeners++;
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    // RenderCustomPaint detaches its listener both when the delegate is
    // replaced and when the render object leaves the tree.
    if (--_listeners != 0) return;
    for (final entry in _lines.values) {
      entry.line.dispose();
    }
    _lines.clear();
  }
}
