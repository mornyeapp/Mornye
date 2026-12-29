import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart'
    show desktopNarrowBreakpoint;

/// Where a computer's first Home puts its words and its places.
@immutable
class HomeFirstDeskLayout {
  const HomeFirstDeskLayout._({
    required this.narrow,
    required this.words,
    required this.grid,
    required this.fontSize,
  });

  /// For a page of [size] whose lowest [inset] is under the player. The words
  /// come first in [direction].
  factory HomeFirstDeskLayout.of(
    Size size, {
    required double inset,
    required TextDirection direction,
  }) {
    final width = size.width;
    final floor = size.height - math.max(inset, _edge);
    if (width < desktopNarrowBreakpoint) {
      return HomeFirstDeskLayout._(
        narrow: true,
        // Such a page starts under the title bar by itself.
        words: Rect.fromLTRB(16, 14, math.max(16, width - 16), floor),
        grid: Rect.zero,
        fontSize: 25,
      );
    }
    final need = width < 860 ? 300.0 : 400.0;
    final beside = width - 36 - need - 30;
    final pitch = math.max(
      0.0,
      math.min(math.min((floor - _edge) / 3, beside / 3), 262.0),
    );
    final wordsWidth = width < 860
        ? 284.0
        : width > 1250
        ? 372.0
        : 324.0;
    final middle = Offset(
      width - 24 - 1.47 * pitch - math.max(0, beside - 3 * pitch) * .3,
      (_edge + floor) / 2,
    );
    // The words keep clear of the sidebar, and closer to the places.
    final start =
        12 +
        ((middle.dx - 1.5 * pitch - 12 - wordsWidth) * .5).clamp(12.0, 120.0);
    final words = Rect.fromLTRB(start, _edge, start + wordsWidth, floor);
    final grid = Rect.fromCenter(
      center: middle,
      width: pitch * 3,
      height: pitch * 3,
    );
    Rect placed(Rect rect) => direction == TextDirection.ltr
        ? rect
        : Rect.fromLTRB(
            width - rect.right,
            rect.top,
            width - rect.left,
            rect.bottom,
          );
    return HomeFirstDeskLayout._(
      narrow: false,
      words: placed(words),
      grid: placed(grid),
      fontSize: (wordsWidth * .162).roundToDouble(),
    );
  }

  /// Free above the page's content, where a window has its title bar, and
  /// under it without a player.
  static const _edge = 48.0;

  /// The largest step of the grid under the words.
  static const narrowPitch = 190.0;

  /// The words lie over the places instead of beside them.
  final bool narrow;
  final Rect words;

  /// Empty in a [narrow] page, where the places take what the words leave.
  final Rect grid;

  /// The heading's size where it fits.
  final double fontSize;
}
