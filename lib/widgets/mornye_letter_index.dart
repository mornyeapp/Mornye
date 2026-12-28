import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The letters down the edge of a list. A tap or a drag leads to one.
class MornyeLetterIndex extends StatefulWidget {
  const MornyeLetterIndex({super.key, required this.onLetter});

  final ValueChanged<String> onLetter;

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
  String? _last;

  void _at(double y, double height) {
    final letter =
        _all[(y / height * _all.length).floor().clamp(0, _all.length - 1)];
    if (letter == _last) return;
    _last = letter;
    HapticFeedback.selectionClick();
    widget.onLetter(letter);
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
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => _at(details.localPosition.dy, height),
            onTapUp: (_) => _last = null,
            onVerticalDragStart: (details) =>
                _at(details.localPosition.dy, height),
            onVerticalDragUpdate: (details) =>
                _at(details.localPosition.dy, height),
            onVerticalDragEnd: (_) => _last = null,
            onVerticalDragCancel: () => _last = null,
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
