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
    still: !MaterialMotionScope.allows(context, MaterialMotionTier.mid),
    textDirection: Directionality.of(context),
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
  });

  /// 1 as the picture of its page.
  final double open;

  /// 1 as a small button.
  final double small;
  final double hover;

  /// The room its name takes at the bottom while it is a tile.
  final double labelRoom;

  double get rest => 1 - open.clamp(0.0, 1.0) - small.clamp(0.0, 1.0);

  @override
  bool operator ==(Object other) =>
      other is PlaceTilePose &&
      other.open == open &&
      other.small == small &&
      other.hover == hover &&
      other.labelRoom == labelRoom;

  @override
  int get hashCode => Object.hash(open, small, hover, labelRoom);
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

/// The part on its way out of a picture as another one comes in.
class PartChange {
  const PartChange(this.from, this.direction, this.progress);

  final SettingsPart from;

  /// 1 toward a later part, -1 toward an earlier one.
  final int direction;
  final Animation<double> progress;
}

/// Paints the ground of a tile and its picture.
class PlaceTilePainter extends CustomPainter {
  PlaceTilePainter({
    required this.motion,
    required this.place,
    required this.part,
    required this.pose,
    required this.scheme,
    required this.row,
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

  final PlaceMotion motion;
  final SettingsPlace place;

  /// The part whose picture shows once the place is open.
  final SettingsPart part;
  final PlaceTilePose pose;
  final ColorScheme scheme;
  final Color row;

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
    final colors = placeTileColors(scheme, place, row, pose);
    final ground = Paint()..color = colors.ground;
    final notch = place == SettingsPlace.appearance
        ? (1 - (open + small) * 2.2).clamp(0.0, 1.0)
        : 0.0;
    canvas.save();
    if (notch > .02) {
      final outline = stageOutline(
        box,
        radius,
        Offset(size.width - buttonRadius, size.height - buttonRadius),
        _bite * notch,
      );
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
      _paintPicture(canvas, size, open, colors.ground, colors.on);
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
    final words = broad && !free ? size.width * _wordsShare * (1 - open) : 0.0;
    final mirrored = motion.pictures.look.textDirection == TextDirection.rtl;
    final room = Rect.fromLTRB(
      mirrored ? 0 : words,
      0,
      size.width - (mirrored ? words : 0),
      size.height - (broad ? 0 : pose.labelRoom * (1 - open)),
    );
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
        ground: ground,
        onGround: on,
      );
      canvas.restore();
    }

    final first = place.parts.first;
    final held = Offset(drag?.value ?? 0, 0);
    final change = this.change;
    final along = change?.progress.value ?? 1;
    if (part != first && open < .98) {
      // The tile shows the place's first part, its page may open on another.
      picture(first, shown * (1 - _smooth((open - .25) / .35)));
      picture(part, shown * _smooth((open - .3) / .4));
    } else if (change != null && along < 1) {
      final step = change.direction.toDouble();
      final eased = 1 - math.pow(1 - along, 3).toDouble();
      Offset shift(double by) => wide ? Offset(0, by * .85) : Offset(by, 0);
      picture(
        change.from,
        shown * (1 - along * 1.8),
        shift(-step * 40 * along) + held,
      );
      picture(part, shown * along, shift(step * 40 * (1 - eased)) + held);
    } else {
      picture(part, shown, held);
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
      old.scheme != scheme ||
      old.row != row ||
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
                scheme: scheme,
                row: row,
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
