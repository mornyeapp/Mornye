import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/pictures/place_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/small_app.dart';
import 'package:mornye/screens/settings/places/place_motion.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/home_stage/stage_layout.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The look the pictures of Settings are drawn with here.
PictureLook placeLookOf(BuildContext context) {
  final theme = Theme.of(context);
  return PictureLook(
    scheme: theme.colorScheme,
    fontFamily: theme.textTheme.bodyMedium?.fontFamily,
    computer: isDesktopPlatform,
    tablet: materialWideLayout(context) && !isDesktopPlatform,
    still: !MaterialMotionScope.allows(
      context,
      MaterialMotionTier.mid,
      MotionArea.pictures,
    ),
    textDirection: Directionality.of(context),
    pixelRatio: MediaQuery.devicePixelRatioOf(context),
  );
}

/// How a place's tile is painted: a small picture among the others, the page's
/// own picture, one of the small buttons, or on its way between them.
@immutable
class PlaceTilePose {
  const PlaceTilePose({
    this.open = 0,
    this.small = 0,
    this.hover = 0,
    this.labelRoom = 0,
    this.tileSize,
    this.headSize,
  });

  /// 1 as the picture of its page.
  final double open;

  /// 1 as a small button.
  final double small;
  final double hover;

  /// The room its name takes at the bottom while it is a tile.
  final double labelRoom;

  /// The resting sizes for pictures whose content can reflow on the way.
  final Size? tileSize;
  final Size? headSize;

  double get rest => 1 - open.clamp(0.0, 1.0) - small.clamp(0.0, 1.0);

  @override
  bool operator ==(Object other) =>
      other is PlaceTilePose &&
      other.open == open &&
      other.small == small &&
      other.hover == hover &&
      other.labelRoom == labelRoom &&
      other.tileSize == tileSize &&
      other.headSize == headSize;

  @override
  int get hashCode =>
      Object.hash(open, small, hover, labelRoom, tileSize, headSize);
}

/// The ground of a tile and the colour of what stands on it.
({Color ground, Color on, Color quiet}) placeTileColors(
  ColorScheme scheme,
  SettingsPlace place,
  Color row, [
  PlaceTilePose pose = const PlaceTilePose(),
]) {
  final open = pose.open.clamp(0.0, 1.0);
  final (ground, on, quiet) = switch (place) {
    SettingsPlace.appearance => (
      scheme.primaryContainer,
      scheme.onPrimaryContainer,
      scheme.onPrimaryContainer.withValues(alpha: .78),
    ),
    SettingsPlace.general => (
      scheme.tertiaryContainer,
      scheme.onTertiaryContainer,
      scheme.onTertiaryContainer.withValues(alpha: .78),
    ),
    _ => (row, scheme.onSurface, scheme.onSurfaceVariant),
  };
  return (
    ground: Color.lerp(
      Color.lerp(ground, row, pose.small.clamp(0.0, 1.0)),
      scheme.primaryContainer,
      open,
    )!,
    on: Color.lerp(on, scheme.onPrimaryContainer, open)!,
    quiet: quiet,
  );
}

typedef _PicturePose = ({SettingsPart part, double alpha, double shift});

/// Each part visible when the selection changed, in paint order. A rapid
/// third pick can catch two pictures partway through their crossfade.
class PartChange {
  PartChange(
    SettingsPart from,
    this.to,
    this.direction,
    this.progress, {
    PartChange? interrupted,
    double drag = 0,
  }) : _start =
           interrupted?._capture(drag) ??
           [(part: from, alpha: 1.0, shift: drag)];

  final List<_PicturePose> _start;
  final SettingsPart to;

  /// The side the next picture enters from, along its axis.
  final int direction;
  final Animation<double> progress;

  /// A picture still on screen has less of the way left on a quick return.
  double get remaining {
    for (final pose in _start) {
      if (pose.part == to) return (1 - pose.alpha).clamp(.35, 1);
    }
    return 1;
  }

  // Sample only on interruption. Keep at most one entry per part and
  // never retain the previous change or a rendered image.
  List<_PicturePose> _capture(double drag) {
    final poses = <_PicturePose>[];
    _draw((part, alpha, shift) {
      if (alpha > .01) {
        poses.add((part: part, alpha: alpha, shift: shift + drag));
      }
    });
    return poses;
  }

  void _draw(void Function(SettingsPart, double, double) draw) {
    final t = progress.value;
    final distance = direction * 40.0;
    final left = 1 - t;
    final shift = left * left * left;
    var returning = false;
    for (final pose in _start) {
      if (pose.part == to) {
        returning = true;
        draw(to, pose.alpha + (1 - pose.alpha) * t, pose.shift * shift);
      } else {
        draw(pose.part, pose.alpha * (1 - t * 1.8), pose.shift - distance * t);
      }
    }
    if (!returning) draw(to, t, distance * shift);
  }
}

/// Paints the ground of a tile and its picture.
class PlaceTilePainter extends CustomPainter {
  PlaceTilePainter({
    required this.motion,
    required this.place,
    required this.part,
    required this.pose,
    required this.colors,
    required this.wide,
    required this.broad,
    this.seen = true,
    this.moving = true,
    this.change,
    this.drag,
  }) : super(
         repaint: !seen || !moving
             ? null
             : change == null && drag == null
             ? motion
             : Listenable.merge([motion, ?change?.progress, ?drag]),
       );

  static const double corner = 28;
  static const double openCorner = 30;
  static const double smallCorner = 18;

  /// The words' part of a wide tile.
  static const double _wordsShare = .46;

  /// The round button in the corner of the first tile.
  static const double buttonRadius = 29;
  static const double _bite = 37;

  static double buttonScale(double open) => (1 - open * 2.2).clamp(0.0, 1.0);

  final PlaceMotion motion;
  final SettingsPlace place;

  /// The part whose picture shows once the place is open.
  final SettingsPart part;
  final PlaceTilePose pose;

  /// The same blend as the label, for as long as this pose is on screen.
  final ({Color ground, Color on, Color quiet}) colors;

  /// Whether the open page has its picture beside the options, whose parts
  /// follow each other downward.
  final bool wide;

  /// Whether the tile has its picture beside its words, not above them.
  final bool broad;

  /// Whether the tile is on the screen, so its picture is drawn and moves.
  final bool seen;
  final bool moving;
  final PartChange? change;

  /// How far a finger holds the picture to the side.
  final ValueNotifier<double>? drag;

  @override
  void paint(Canvas canvas, Size size) {
    final open = pose.open.clamp(0.0, 1.0);
    final small = pose.small.clamp(0.0, 1.0);
    final box = Offset.zero & size;
    final radius = math.min(
      lerpDouble(
        lerpDouble(corner + 8 * pose.hover, openCorner, open)!,
        smallCorner,
        small,
      )!,
      size.shortestSide / 2,
    );
    final ground = Paint()..color = colors.ground;
    final notch = place == SettingsPlace.appearance
        ? buttonScale(open + small)
        : 0.0;
    canvas.save();
    if (notch > .02) {
      // Move the centre with the button. A fixed centre would lose the
      // entire arc as soon as its radius no longer reached the edges.
      final inset = buttonRadius * notch;
      var outline = stageOutline(
        box,
        radius,
        Offset(size.width - inset, size.height - inset),
        _bite * notch,
      );
      final rtl = motion.pictures.look.textDirection == TextDirection.rtl;
      if (rtl) {
        outline = outline.transform(
          (Matrix4.translationValues(
            size.width,
            0,
            0,
          )..scaleByDouble(-1, 1, 1, 1)).storage,
        );
      }
      // The last part of the arc retreats behind the ordinary corner.
      if (_bite * notch < radius) {
        final curve = Radius.circular(radius);
        canvas.clipRRect(
          RRect.fromRectAndCorners(
            box,
            bottomLeft: rtl ? curve : Radius.zero,
            bottomRight: rtl ? Radius.zero : curve,
          ),
        );
      }
      canvas
        ..drawPath(outline, ground)
        ..clipPath(outline);
    } else {
      final outline = RRect.fromRectAndRadius(box, Radius.circular(radius));
      canvas
        ..drawRRect(outline, ground)
        ..clipRRect(outline);
    }
    if (seen) {
      // Pressing scales the already laid out tile. Keep that scale when
      // the page takes over so its first paint uses the same type and icons.
      final tile = pose.tileSize;
      final head = pose.headSize;
      var pictureSize = size;
      if (tile != null && head != null && small == 0 && size.width > 0) {
        final width = lerpDouble(tile.width, head.width, open)!;
        if (width > 0 && (width - size.width).abs() > .001) {
          final scale = size.width / width;
          canvas.scale(scale);
          pictureSize = size / scale;
        }
      }
      if (moving && pose.open != 0 && pose.open != 1) motion.followCard();
      _paintPicture(canvas, pictureSize, open, colors.ground, colors.on);
      if (moving) motion.painted();
    }
    canvas.restore();
  }

  // A small button has no room for a picture or need to hear its clock.
  static double _shown(Size size) =>
      ((math.min(size.width, size.height * 1.4) - 92) / 60).clamp(0.0, 1.0);

  void _paintPicture(
    Canvas canvas,
    Size size,
    double open,
    Color ground,
    Color on,
  ) {
    final shown = _shown(size);
    if (shown <= .01) return;
    // The app on Appearance stands on the tile's own edge.
    final free = place == SettingsPlace.appearance;
    final mirrored = motion.pictures.look.textDirection == TextDirection.rtl;
    Rect roomAt(Size size, double open) {
      final words = broad && !free
          ? size.width * _wordsShare * (1 - open)
          : 0.0;
      return Rect.fromLTRB(
        mirrored ? 0 : words,
        0,
        size.width - (mirrored ? words : 0),
        size.height - (broad ? 0 : pose.labelRoom * (1 - open)),
      );
    }

    final room = roomAt(size, open);
    canvas.save();
    if (!free) canvas.clipRect(room.inflate(1));
    if (pose.hover > .01) {
      final grown = 1 + .035 * pose.hover;
      canvas
        ..translate(room.center.dx, room.center.dy)
        ..scale(grown)
        ..translate(-room.center.dx, -room.center.dy);
    }
    void picture(
      SettingsPart part,
      double alpha, [
      Offset shift = Offset.zero,
    ]) {
      if (alpha <= .01) return;
      final layered = alpha < .99;
      if (layered) {
        canvas.saveLayer(
          room,
          Paint()..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0)),
        );
      } else {
        canvas.save();
      }
      canvas.translate(shift.dx, shift.dy);
      motion.pictures.paint(
        canvas,
        part,
        room,
        open: open,
        tile: pose.tileSize == null ? null : roomAt(pose.tileSize!, 0).size,
        head: pose.headSize,
        // The card clips before the part slides. A hover only enlarges
        // the picture about its centre, so this remains an upper bound.
        visibleBottom: (free ? size.height : room.bottom + 1) - shift.dy,
        ground: ground,
        onGround: on,
      );
      canvas.restore();
    }

    final first = place.parts.first;
    final held = Offset(drag?.value ?? 0, 0);
    final change = this.change;
    final changing = change != null && change.progress.value < 1;
    if (!changing && (part == first || open >= .7)) {
      picture(part, shown, held);
    } else {
      // Back brings the tile's first picture out of the current mix. If
      // it is already there, let that same picture return to its place.
      final tile = 1 - _smooth((open - .25) / .35);
      final page = _smooth((open - .3) / .4);
      if (tile > 0 &&
          part != first &&
          (!changing || !change._start.any((pose) => pose.part == first))) {
        picture(first, shown * tile);
      }
      if (changing) {
        change._draw((part, alpha, by) {
          final shift = (wide ? Offset(0, by * .85) : Offset(by, 0)) + held;
          if (part == first && page < 1) {
            // When its share of the tab change fades away, only the
            // stationary tile remains, even if Back is still held.
            final active = math.max(0.0, alpha);
            final amount = tile + (1 - tile) * active;
            if (amount <= .01) return;
            picture(part, shown * amount, shift * (page * active / amount));
          } else {
            picture(part, shown * page * alpha, shift * page);
          }
        });
      } else {
        picture(part, shown * page, held * page);
      }
    }
    canvas.restore();
    // What is larger than its room runs out toward the words.
    if (open < .98 && _runsOut.contains(first)) {
      final solid = ground.withValues(alpha: shown * (1 - open));
      final Rect fade;
      final Alignment from;
      if (!broad) {
        final edge = room.bottom + 2;
        fade = Rect.fromLTRB(0, edge - 26, size.width, edge);
        from = Alignment.bottomCenter;
      } else if (mirrored) {
        fade = Rect.fromLTRB(room.right - 60, 0, room.right + 2, size.height);
        from = Alignment.centerRight;
      } else {
        fade = Rect.fromLTRB(room.left - 2, 0, room.left + 60, size.height);
        from = Alignment.centerLeft;
      }
      canvas.drawRect(
        fade,
        Paint()
          ..shader = LinearGradient(
            begin: from,
            end: -from,
            colors: [solid, ground.withValues(alpha: 0)],
          ).createShader(fade),
      );
    }
  }

  /// The pictures that are larger than the room of a tile.
  static const _runsOut = {
    SettingsPart.layout,
    SettingsPart.player,
    SettingsPart.reading,
    SettingsPart.folders,
  };

  static double _smooth(double x) {
    final t = x.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  @override
  bool shouldRepaint(PlaceTilePainter old) =>
      old.motion != motion ||
      old.place != place ||
      old.part != part ||
      old.pose != pose ||
      old.colors != colors ||
      old.wide != wide ||
      old.broad != broad ||
      old.seen != seen ||
      // Pausing detaches the listener but leaves the same picture on
      // screen. On resuming, another viewer may have advanced the scene.
      (!old.moving && moving) ||
      old.change != change ||
      old.drag != drag;

  @override
  bool shouldRebuildSemantics(PlaceTilePainter oldDelegate) => false;
}

/// A tile with its name and its one line about how things are set.
class PlaceTileBox extends StatelessWidget {
  const PlaceTileBox({
    super.key,
    required this.motion,
    required this.place,
    required this.part,
    required this.pose,
    required this.title,
    required this.fact,
    required this.broad,
    this.wide = false,
    this.seen = true,
    this.change,
    this.drag,
  });

  final PlaceMotion motion;
  final SettingsPlace place;
  final SettingsPart part;
  final PlaceTilePose pose;
  final String title;
  final String fact;

  /// Whether the tile has its picture beside its words, not above them.
  final bool broad;
  final bool wide;
  final PartChange? change;
  final ValueNotifier<double>? drag;

  /// Whether its picture can move: a tile past the edge of the page rests.
  final bool seen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final row = settingsGroupColor(context);
    final colors = placeTileColors(scheme, place, row, pose);
    final phone = materialPhoneLayout(context);
    final label =
        (1 - pose.small * 2.6).clamp(0.0, 1.0) *
        (1 - pose.open * 4.5).clamp(0.0, 1.0);
    final glyph = pose.small.clamp(0.0, 1.0);
    final start = phone ? 18.0 : 24.0;
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: PlaceTilePainter(
                motion: motion,
                place: place,
                part: part,
                pose: pose,
                colors: colors,
                wide: wide,
                broad: broad,
                seen:
                    seen && PlaceTilePainter._shown(constraints.biggest) > .01,
                moving: TickerMode.valuesOf(context).enabled,
                change: change,
                drag: drag,
              ),
            ),
          ),
          if (label > .01)
            PositionedDirectional(
              start: start,
              end: phone ? 14 : 20,
              bottom: phone ? 13 : 18,
              child: Opacity(
                opacity: label,
                child: _TileWords(
                  title: title,
                  fact: fact,
                  color: colors.on,
                  quiet: colors.quiet,
                  titleSize: phone
                      ? (broad ? 22 : 18.5)
                      : broad
                      ? 26
                      : 21,
                  factSize: phone ? 14 : 15.5,
                  // The pictures of the wide tiles stand beside the words.
                  width: switch (place) {
                    SettingsPlace.appearance =>
                      SmallApp.before(
                            constraints.biggest,
                            computer: isDesktopPlatform,
                          ) -
                          start -
                          10,
                    _ when broad => constraints.maxWidth * .53 - start,
                    _ => double.infinity,
                  },
                  factLines: broad ? 2 : 1,
                ),
              ),
            ),
          if (glyph > .4)
            Center(
              child: AppIcon(
                place.icon,
                size: 24 * ((glyph - .4) / .6),
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

class _TileWords extends StatelessWidget {
  const _TileWords({
    required this.title,
    required this.fact,
    required this.color,
    required this.quiet,
    required this.titleSize,
    required this.factSize,
    required this.width,
    required this.factLines,
  });

  final String title;
  final String fact;
  final Color color;
  final Color quiet;
  final double titleSize;
  final double factSize;
  final double width;
  final int factLines;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: placeTileMaxTextScale,
      child: Align(
        alignment: AlignmentDirectional.bottomStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: math.max(0, width)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  title,
                  maxLines: 1,
                  style: text.titleLarge?.copyWith(
                    color: color,
                    fontSize: titleSize,
                    height: 1.18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                // A fact that is still being read keeps its line.
                fact.isEmpty ? '\u00a0' : fact,
                maxLines: factLines,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium?.copyWith(
                  color: quiet,
                  fontSize: factSize,
                  height: 1.3,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The most the words on a tile grow: past it they would not fit beside each
/// other, and the page behind the tile has every word at full size.
const double placeTileMaxTextScale = 1.35;

/// The room for a tile's words at the text size set.
double placeLabelRoom(BuildContext context) {
  final phone = materialPhoneLayout(context);
  final scale =
      MediaQuery.textScalerOf(
        context,
      ).clamp(maxScaleFactor: placeTileMaxTextScale).scale(20) /
      20;
  return phone ? 18 + 42 * scale : 24 + 54 * scale;
}
