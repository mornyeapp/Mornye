import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';

/// The app in small: a phone, or a window on a computer.
class SmallApp {
  const SmallApp(this.kit, this.box, this.unit);

  /// The app in [room]: beside the label in a tile, in the middle of a page's
  /// head once [open]. [above] the label it is larger, and runs out behind it.
  factory SmallApp.of(
    PictureCanvas kit,
    Rect room,
    double open, {
    bool above = false,
  }) {
    final computer = kit.look.computer;
    final width = above
        ? mix(
            computer
                ? math.min(room.width * .62, room.height * 2)
                : math.min(room.width * .52, room.height * 1.1),
            _widthIn(room.size, 1, computer: computer),
            open,
          )
        : _widthIn(room.size, open, computer: computer);
    final height = computer ? width / 1.46 : width * 2.02;
    final spare = room.height - height;
    final beside = above ? .5 : _beside(computer: computer);
    final middle = mix(kit.isRtl ? 1 - beside : beside, .5, open);
    return SmallApp(
      kit,
      Rect.fromLTWH(
        room.left + room.width * middle - width / 2,
        room.top + (spare > 24 ? spare / 2 : math.max(12, room.height * .1)),
        width,
        height,
      ),
      width / (computer ? 340 : 180),
    );
  }

  static double _beside({required bool computer}) => computer ? .7 : .67;

  static double _widthIn(Size room, double open, {required bool computer}) =>
      computer
      ? math.min(
          math.min(room.width * mix(.54, .86, open), room.height * 1.24),
          380.0,
        )
      : math.min(math.min(room.width * .46, room.height * .66), 204.0);

  /// The width a [tile] has before the app, for the words beside it.
  static double before(Size tile, {required bool computer}) =>
      tile.width * _beside(computer: computer) -
      _widthIn(tile, 0, computer: computer) / 2;

  final PictureCanvas kit;
  final Rect box;

  /// One of its own points on this canvas.
  final double unit;

  bool get computer => kit.look.computer;
  double get x => box.left;
  double get y => box.top;

  // Allow an extra logical pixel for the antialiased edge of a drawing.
  bool belowClip(double top) => top > kit.visibleBottom + 1;

  /// The song that plays in it, and what its shelf shows.
  static const song = 0;
  static int shelf(int i) => i * 3 + 1;

  /// Its body in [color], and what [draw] puts on it.
  void show(Color color, VoidCallback draw) {
    final corner = Radius.circular((computer ? 14 : 25) * unit);
    final body = RRect.fromRectAndRadius(box, corner);
    kit.canvas
      ..drawShadow(Path()..addRRect(body), const Color(0xFF000000), 7, false)
      ..drawRRect(body, kit.fillPaint(color));
    kit.clipped(body, draw);
  }

  /// The bar with its tabs, the one at [at] in front.
  void bar(ColorScheme scheme, {int at = 0}) {
    final u = unit;
    if (computer) {
      kit.box(
        x + 8 * u,
        y + 8 * u,
        36 * u,
        box.height - 16 * u,
        18 * u,
        scheme.surfaceContainer,
      );
      kit.mark(x + 26 * u, y + 24 * u, 11 * u, scheme.primary);
      for (var i = 0; i < 4; i++) {
        final row = y + (40 + i * 30) * u;
        if (i == at) {
          kit.box(
            x + 12 * u,
            row,
            28 * u,
            22 * u,
            11 * u,
            scheme.secondaryContainer,
          );
        }
        _tab(x + 26 * u, row + 11 * u, 3.6 * u, scheme, here: i == at);
      }
      return;
    }
    final top = box.bottom - 46 * u;
    if (belowClip(top)) return;
    kit.box(
      x + 9 * u,
      top,
      box.width - 18 * u,
      34 * u,
      17 * u,
      scheme.surfaceContainer,
    );
    for (var i = 0; i < 4; i++) {
      final cx = x + (30 + i * 40) * u;
      if (i == at) {
        kit.box(
          cx - 17 * u,
          top + 5 * u,
          34 * u,
          24 * u,
          12 * u,
          scheme.secondaryContainer,
        );
      }
      _tab(cx, top + 17 * u, 3.8 * u, scheme, here: i == at);
    }
  }

  void _tab(
    double cx,
    double cy,
    double radius,
    ColorScheme scheme, {
    required bool here,
  }) => kit.dot(
    cx,
    cy,
    radius,
    here ? scheme.onSurface : scheme.onSurfaceVariant,
  );

  /// Home, with one picture and its Play button.
  void home(ColorScheme scheme) {
    final u = unit;
    final size = (computer ? 112 : 152) * u;
    final left = x + (computer ? 58 : 14) * u;
    final top = y + (computer ? 40 : 46) * u;
    final playX = left + size * .87;
    final playY = top + size * .87;
    kit
      ..box(x, y, box.width, box.height, 0, scheme.surface)
      ..text(
        kit.facts.words.greeting,
        left,
        y + 31 * u,
        15.5 * u,
        720,
        scheme.onSurface,
        maxWidth: box.right - left - 12 * u,
      )
      ..cover(
        song,
        left + size / 2,
        top + size / 2,
        size / 2,
        corner: 20 * u,
        bite: (x: playX, y: playY, radius: 28 * u),
      )
      ..shape(
        SoftShape.cookie9,
        playX,
        playY,
        22 * u,
        scheme.primary,
        kit.now * .25,
      )
      ..glyph(Icons.play_arrow, playX + u, playY, 19 * u, scheme.onPrimary);
    if (computer) {
      final beside = left + 134 * u;
      _title(beside, top + 40 * u, 17 * u, 12 * u, 18 * u, scheme, 118 * u);
      kit.wave(
        beside,
        top + 82 * u,
        118 * u,
        .42,
        height: 3 * u,
        thickness: 3 * u,
        length: 16 * u,
        color: scheme.primary,
        rest: scheme.outlineVariant,
      );
      for (var i = 0; i < 5; i++) {
        kit.cover(
          shelf(i),
          left + (24 + i * 54) * u,
          top + 150 * u,
          24 * u,
          corner: 8 * u,
        );
      }
    } else {
      _title(
        left + 2 * u,
        top + 173 * u,
        14.5 * u,
        11.5 * u,
        17 * u,
        scheme,
        size,
      );
      // Neither the shelf nor the tabs below it have entered the card yet.
      if (belowClip(top + (228 - 23) * u)) return;
      for (var i = 0; i < 3; i++) {
        kit.cover(
          shelf(i),
          left + (24 + i * 52) * u,
          top + 228 * u,
          23 * u,
          corner: 9 * u,
        );
      }
    }
    bar(scheme);
  }

  void _title(
    double left,
    double base,
    double size,
    double small,
    double gap,
    ColorScheme scheme,
    double maxWidth,
  ) => kit
    ..songText(
      song,
      left,
      base,
      size,
      700,
      scheme.onSurface,
      maxWidth: maxWidth,
    )
    ..songText(
      song,
      left,
      base + gap,
      small,
      520,
      scheme.onSurfaceVariant,
      artist: true,
      maxWidth: maxWidth,
    );
}
