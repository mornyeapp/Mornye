import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerEvent, kPrimaryButton;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The letters down the edge of a list. A tap or a drag leads to one.
class MornyeLetterIndex extends StatefulWidget {
  const MornyeLetterIndex({super.key, required this.onLetter, this.onCancel});

  final ValueChanged<String> onLetter;
  final VoidCallback? onCancel;

  static const letters = [
    'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', //
    'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z', '#',
  ];

  /// Where a finger can hold it.
  static const double width = 24;

  @override
  State<MornyeLetterIndex> createState() => _MornyeLetterIndexState();
}

class _MornyeLetterIndexState extends State<MornyeLetterIndex> {
  static const _all = MornyeLetterIndex.letters;
  static const double _line = 16;
  static const double _tightest = 11;
  int? _pointer;
  String? _last;

  void _at(double y, double height, int step) {
    if (!mounted) return;
    // Map the center of each visible label to its own letter. The last
    // half cell must also fit any remaining letters, including #.
    final count = (_all.length / step).ceil();
    final cell = y / height * count - .5;
    final last = (count - 1) * step;
    final index = cell <= count - 1
        ? (cell * step).round()
        : last + ((cell - count + 1) * 2 * (_all.length - last)).floor();
    final letter = _all[index.clamp(0, _all.length - 1)];
    if (letter == _last) return;
    _last = letter;
    HapticFeedback.selectionClick();
    widget.onLetter(letter);
  }

  void _release(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _last = null;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.maxHeight;
      final height = math.min(room, _all.length * _line);
      // A low window names every second letter, or fewer; a finger still
      // finds those between them.
      var step = 1;
      while ((_all.length / step).ceil() * _tightest > height) {
        step++;
        if (step > 6) return const SizedBox.shrink();
      }
      final style = Theme.of(context).textTheme.labelSmall?.copyWith(
        fontSize: 11,
        height: 1,
        letterSpacing: 0,
        fontWeight: FontWeight.w600,
        color: Theme.of(context).colorScheme.primary,
      );
      return Center(
        child: ExcludeSemantics(
          // A whole letter can be smaller than the drag threshold. Follow
          // the first finger directly in this dedicated strip.
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (event) {
              if (_pointer != null || event.buttons != kPrimaryButton) return;
              _pointer = event.pointer;
              _at(event.localPosition.dy, height, step);
            },
            onPointerMove: (event) {
              if (event.pointer == _pointer) {
                _at(event.localPosition.dy, height, step);
              }
            },
            onPointerUp: _release,
            onPointerCancel: (event) {
              if (mounted && event.pointer == _pointer) widget.onCancel?.call();
              _release(event);
            },
            child: SizedBox(
              width: MornyeLetterIndex.width,
              height: height,
              child: MediaQuery.withNoTextScaling(
                child: Column(
                  children: [
                    for (var i = 0; i < _all.length; i += step)
                      Expanded(
                        child: Center(child: Text(_all[i], style: style)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
