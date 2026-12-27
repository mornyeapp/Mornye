import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/picture_sheet/sheet_pen.dart';

/// The signs a message can carry, by the name the server uses.
const _newsIcons = {
  'news': Icons.campaign_rounded,
  'alert': Icons.priority_high_rounded,
  'heart': Icons.favorite_rounded,
  'sparkle': Icons.auto_awesome_rounded,
  'star': Icons.star_rounded,
  'music': Icons.music_note_rounded,
  'download': Icons.download_rounded,
  'tools': Icons.build,
  'coffee': Icons.local_cafe_rounded,
  'extension': Icons.extension_rounded,
};

/// The sign called [name], or the usual one where there is none.
IconData newsIcon(String? name, {required bool urgent}) =>
    _newsIcons[name] ?? _newsIcons[urgent ? 'alert' : 'news']!;

/// A word from the makers of the app: one voice, and rings of the same shape
/// that go out from it.
class NewsPicture extends SheetPicture {
  const NewsPicture({this.urgent = false, this.icon});

  @override
  final bool urgent;

  /// The name of its sign, null for the usual one.
  final String? icon;

  @override
  bool get backed => true;

  @override
  void paint(SheetPen pen, Rect room) {
    final outline = urgent ? SoftShape.burst : SoftShape.cookie9;
    final x = room.center.dx;
    final y = room.top + room.height * (pen.phone ? .54 : .5);
    final radius = math.min(room.width * .19, room.height * .3);
    final shown = pen.arrival(.12, 200, .56);
    final turn = pen.now * .12;
    final every = urgent ? 1.9 : 2.9;
    final since = pen.open - .4;
    for (var i = 0; i < 3; i++) {
      if (since < i * every / 3) continue;
      final out = (since / every - i / 3) % 1;
      pen.faded(
        (1 - out) * .55,
        () => pen.ring(
          outline,
          x,
          y,
          radius * (1 + out * 1.25),
          mix(5, 1.5, out),
          pen.accent,
          turn,
        ),
      );
    }
    pen.shape(outline, x, y, radius * shown, pen.accent, turn);
    if (shown <= .3) return;
    final call = since > 0 ? since % every : 1.0;
    final wiggle = call < .6 ? math.sin(call * 24) * .13 * (1 - call / .6) : 0;
    final sign = newsIcon(icon, urgent: urgent);
    if (urgent) {
      pen.glyph(
        sign,
        x,
        y,
        radius * 1.02 * shown * (1 + wiggle.abs() * .6),
        pen.onAccent,
      );
    } else {
      pen.glyph(
        sign,
        x,
        y,
        radius * .98 * shown,
        pen.onAccent,
        turn: wiggle.toDouble(),
        mirrored: pen.isRtl && sign == Icons.campaign_rounded,
      );
    }
  }
}
