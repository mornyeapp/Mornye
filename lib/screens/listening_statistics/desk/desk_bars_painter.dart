import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/listening_statistics/bar_stage.dart'
    show BarPlace;
import 'package:mornye/screens/listening_statistics/desk/desk_bar_labels.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_bars_scene.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/services/listening_chart.dart';

/// The colours of the wide chart on its page.
@immutable
class DeskBarColors {
  DeskBarColors(ColorScheme scheme, this.page)
    : bar = scheme.primary,
      quiet = Color.lerp(page, scheme.primary, .36)!,
      band = Color.lerp(
        page,
        scheme.primaryContainer,
        scheme.brightness == Brightness.light ? .75 : .5,
      )!,
      stub = scheme.outlineVariant,
      chosenStub = scheme.onSurfaceVariant,
      grip = scheme.onSurface,
      before = scheme.tertiary,
      pill = scheme.secondaryContainer,
      focus = scheme.secondary;

  final Color page;
  final Color bar;
  final Color quiet;
  final Color band;
  final Color stub;
  final Color chosenStub;
  final Color grip;
  final Color before;
  final Color pill;
  final Color focus;

  @override
  bool operator ==(Object other) =>
      other is DeskBarColors &&
      other.page == page &&
      other.bar == bar &&
      other.band == band &&
      other.stub == stub &&
      other.grip == grip &&
      other.before == before &&
      other.pill == pill;

  @override
  int get hashCode => Object.hash(page, bar, band, stub, grip, before, pill);
}

class DeskBarsPainter extends CustomPainter {
  DeskBarsPainter({
    required this.scene,
    required this.labels,
    required this.colors,
    required this.today,
    required this.still,
    required this.focused,
    required super.repaint,
  });

  final DeskBarsScene scene;
  final DeskBarLabels labels;
  final DeskBarColors colors;
  final DateTime today;

  /// Whether nothing moves: everything shows at once.
  final bool still;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    if (scene.isEmpty) return;
    final dim = scene.dim.value.clamp(0.0, 1.0);
    _band(canvas, dim);
    _bars(canvas, size, dim);
    _before(canvas);
    _grips(canvas, dim);
    _edges(canvas, size);
    _times(canvas, size, dim);
    _names(canvas, size);
    if (focused) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          scene.stage.edge - 12,
          2,
          size.width - scene.stage.edge + 12,
          size.height - 2,
          const Radius.circular(20),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = colors.focus,
      );
    }
  }

  static Color _faded(Color color, double shown) =>
      shown >= 1 ? color : color.withValues(alpha: color.a * shown);

  /// Where the band around a span starts and ends.
  (double, double) get _ends {
    final slots = scene.stage.slots;
    final reach = slots.bar / 2 + slots.bandPad;
    return (scene.left.value - reach, scene.right.value + reach);
  }

  void _band(Canvas canvas, double dim) {
    final shown = (scene.band.value * dim).clamp(0.0, 1.0);
    if (shown < .01) return;
    final (left, right) = _ends;
    final ground = scene.ground;
    canvas.drawRRect(
      RRect.fromLTRBR(
        left,
        ground - scene.top.value - DeskBarsScene.bandRise,
        right,
        ground + _nameTop + _nameHeight + 6,
        Radius.circular(math.min(26, scene.stage.slots.bar * .36 + 6)),
      ),
      Paint()..color = _faded(colors.band, shown),
    );
  }

  /// The bars and how the chosen ones stand out, each on its way from where
  /// it was.
  void _bars(Canvas canvas, Size size, double dim) {
    final stage = scene.stage;
    final slots = stage.slots;
    final ground = scene.ground;
    final scale = scene.scale;
    final (left, right) = (scene.left.value, scene.right.value);
    final widen =
        math.min(4, slots.gap * .4) * (1 - scene.band.value.clamp(0.0, 1.0));
    final seam = still ? 0.0 : stage.seam;
    final ink = Paint();
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = _faded(colors.page, seam);

    double chosen(double x) {
      if (dim == 0) return 0;
      final away = math.max(math.max(left - x, x - right), 0) / slots.slot;
      return (1 - away).clamp(0.0, 1.0) * dim;
    }

    void upright(
      BarPlace place,
      int bar, {
      double cap = 1,
      double foot = 1,
      bool parted = false,
    }) {
      if (place.shown < .01 ||
          place.x + place.width / 2 < 0 ||
          place.x - place.width / 2 > size.width) {
        return;
      }
      final height = place.height * scale;
      if (height < .8) return;
      final near = chosen(place.x);
      final passed = (scene.passed[bar]?.value ?? 0) * (1 - near) * dim;
      final width = place.width + widen * near;
      final lift = place.lift * scale;
      // Days in a pile overlap a little, or hairlines would show in it.
      final sunk = parted && stage.isFanning
          ? math.min(lift, 4) * (1 - seam)
          : 0.0;
      final bottom = ground - lift + sunk;
      final head = Radius.circular(
        math.min(math.min(width * .28, 22.0), height) * cap,
      );
      final base = Radius.circular(
        math.min(math.min(width * .12, 7.0), height / 2) * foot,
      );
      final shape = RRect.fromLTRBAndCorners(
        place.x - width / 2,
        ground - lift - height,
        place.x + width / 2,
        bottom,
        topLeft: head,
        topRight: head,
        bottomLeft: base,
        bottomRight: base,
      );
      final color = dim == 0
          ? colors.bar
          : Color.lerp(
              colors.quiet,
              colors.bar,
              math.max(1 - dim, math.max(near, passed * .35)),
            )!;
      canvas.drawRRect(shape, ink..color = _faded(color, place.shown));
      if (parted && seam > .01) canvas.drawRRect(shape, line);
    }

    for (final MapEntry(key: month, value: piece) in stage.months.entries) {
      upright(
        stage.at(piece),
        stage.byMonth ? stage.barOfMonth(month) : -1,
        cap: stage.monthCap(month),
      );
    }
    if (stage.days.isEmpty) return;
    final first = calendarDay(stage.chart!.window.start);
    final now = calendarDay(today);
    final stubs = still ? 1.0 : stage.stubs;
    for (final MapEntry(key: day, value: piece) in stage.days.entries) {
      final place = stage.at(piece);
      if (piece.to.height > 0 || piece.from.height > 0) {
        upright(
          place,
          stage.byMonth ? -1 : day - first,
          cap: stage.dayCap(day),
          foot: place.lift < 1 ? 1 : stage.foot,
          parted: true,
        );
      } else if (!stage.byMonth && day <= now && place.shown > .01) {
        final width = math.min(place.width, 18.0);
        canvas.drawRRect(
          RRect.fromLTRBR(
            place.x - width / 2,
            ground - 4,
            place.x + width / 2,
            ground,
            const Radius.circular(2),
          ),
          ink
            ..color = _faded(
              chosen(place.x) > .5 ? colors.chosenStub : colors.stub,
              stubs * place.shown,
            ),
        );
      }
    }
  }

  /// The period before, as a line across each bar that draws itself from the
  /// first to the last.
  void _before(Canvas canvas) {
    final along = scene.compare.value;
    if (along < .01) return;
    final slots = scene.stage.slots;
    final count = slots.window.bars;
    final scale = scene.scale;
    final halo = Paint()..color = colors.page;
    final ink = Paint()..color = colors.before;
    for (var bar = 0; bar < count; bar++) {
      final height = scene.heightOfBefore(bar) * scale;
      if (height == 0) continue;
      final drawn = (along * 1.5 - bar / count * .5).clamp(0.0, 1.0);
      final width = (slots.bar + math.min(slots.gap - 2, 8)) * drawn;
      if (width < 5) continue;
      final line = Rect.fromCenter(
        center: Offset(slots.middle(bar), scene.ground - height),
        width: width,
        height: 4,
      );
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(line.inflate(2), const Radius.circular(4)),
          halo,
        )
        ..drawRRect(
          RRect.fromRectAndRadius(line, const Radius.circular(2)),
          ink,
        );
    }
  }

  /// An end to pull on each side of the band.
  void _grips(Canvas canvas, double dim) {
    final shown = (scene.band.value * dim).clamp(0.0, 1.0);
    if (shown < .02) return;
    final (left, right) = _ends;
    final y = scene.ground - math.min(scene.top.value, 150) * .5;
    final side = scene.pullsBoth ? 0 : scene.gripSide;
    for (final (x, end) in [(left, -1), (right, 1)]) {
      final grown = side == end || side == 0 && scene.gripSide != 0
          ? scene.grip.value
          : 0.0;
      final grip = Rect.fromCenter(
        center: Offset(x, y),
        width: 5 + 2 * grown,
        height: 30 + 10 * grown,
      );
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(grip.inflate(3), const Radius.circular(8)),
          Paint()..color = _faded(colors.page, shown),
        )
        ..drawRRect(
          RRect.fromRectAndRadius(grip, const Radius.circular(4)),
          Paint()..color = _faded(colors.grip, shown),
        );
    }
  }

  /// Days and months come and leave through soft edges.
  void _edges(Canvas canvas, Size size) {
    if (scene.stage.isResting) return;
    final clear = colors.page.withValues(alpha: 0);
    for (final (from, to) in [(0.0, 12.0), (size.width, size.width - 12)]) {
      final area = Rect.fromLTRB(
        math.min(from, to),
        0,
        math.max(from, to),
        scene.ground + 1,
      );
      canvas.drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: from < to ? Alignment.centerLeft : Alignment.centerRight,
            end: from < to ? Alignment.centerRight : Alignment.centerLeft,
            colors: [colors.page, clear],
          ).createShader(area),
      );
    }
  }

  /// Paints [text] [shown] far in, without a layer once it is there.
  static void _write(Canvas canvas, TextPainter text, Offset at, double shown) {
    if (shown <= .01) return;
    if (shown >= .99) {
      text.paint(canvas, at);
      return;
    }
    canvas.saveLayer(
      (at & text.size).inflate(4),
      Paint()..color = Color.fromRGBO(0, 0, 0, shown),
    );
    text.paint(canvas, at);
    canvas.restore();
  }

  /// The time of the longest bar gives the others their scale. A bar the
  /// pointer passes while another one is kept says its own.
  void _times(Canvas canvas, Size size, double dim) {
    final stage = scene.stage;
    final chart = scene.spans.chart;
    if (chart.longestBar == 0) return;
    void say(int bar, double shown) {
      if (shown <= .01) return;
      final text = labels.time(bar, chart.bars[bar]);
      final edge = stage.edge;
      _write(
        canvas,
        text,
        Offset(
          (stage.slots.middle(bar) - text.width / 2).clamp(
            edge,
            math.max(edge, size.width - edge - text.width),
          ),
          scene.ground - stage.heightOf(bar) * scene.scale - text.height - 6,
        ),
        shown,
      );
    }

    final rested = still
        ? 1.0
        : ((stage.secondsInWindow - .7) * 4).clamp(0.0, 1.0);
    say(
      chart.bars.lastIndexOf(chart.longestBar),
      rested *
          (1 - dim * 3).clamp(0.0, 1.0) *
          (1 - scene.compare.value * 2).clamp(0.0, 1.0),
    );
    final shown = scene.shown;
    for (final MapEntry(key: bar, :value) in scene.passed.entries) {
      if (shown != null && bar >= shown.from && bar <= shown.to) continue;
      say(bar, value.value.clamp(0.0, 1.0));
    }
  }

  static const _nameTop = 11.0;

  double get _nameHeight => labels.name(0, DeskLabelTone.quiet).height;

  /// The days or months under the bars.
  void _names(Canvas canvas, Size size) {
    final stage = scene.stage;
    final slots = stage.slots;
    final window = slots.window;
    final span = scene.shown;
    final wide = span != null && span.to > span.from;
    final room = labels.room;
    final kept = scene.kept.value;
    final shown = still
        ? 1.0
        : ((stage.secondsInWindow - .15) * 5).clamp(0.0, 1.0);
    final now = calendarDay(today);
    for (var bar = 0; bar < window.bars; bar++) {
      final chosen = span != null && bar >= span.from && bar <= span.to;
      final isEnd = span != null && (bar == span.from || bar == span.to);
      if (!labels.isFixed(bar) && !isEnd) continue;
      if (room > 0 && span != null) {
        if (!isEnd &&
            math.min((bar - span.from).abs(), (bar - span.to).abs()) *
                    slots.slot <
                room) {
          continue;
        }
        if (wide &&
            bar == span.to &&
            (span.to - span.from) * slots.slot < room) {
          continue;
        }
      }
      final onPill = !wide && bar == scene.keptBar && kept > .01;
      final text = labels.name(
        bar,
        onPill && kept > .5
            ? DeskLabelTone.kept
            : chosen
            ? DeskLabelTone.chosen
            : !window.byMonth && calendarDay(window.bar(bar).start) > now
            ? DeskLabelTone.faint
            : DeskLabelTone.quiet,
      );
      final edge = stage.edge;
      final double x = (slots.middle(bar) - text.width / 2).clamp(
        math.min(edge, slots.middle(bar) - slots.bar / 2),
        math.max(edge, size.width - edge - text.width),
      );
      final y = scene.ground + _nameTop;
      if (onPill) {
        canvas.drawRRect(
          RRect.fromLTRBR(
            x - 11,
            y - 4,
            x + text.width + 11,
            y + text.height + 5,
            Radius.circular((text.height + 9) / 2),
          ),
          Paint()..color = _faded(colors.pill, kept.clamp(0.0, 1.0)),
        );
      }
      _write(canvas, text, Offset(x, y), smooth(shown));
    }
  }

  @override
  bool shouldRepaint(DeskBarsPainter old) =>
      old.scene != scene ||
      old.labels != labels ||
      old.colors != colors ||
      old.today != today ||
      old.still != still ||
      old.focused != focused;
}

/// Moves the painted cover along, without painting it again.
class DeskCoverFlow extends FlowDelegate {
  DeskCoverFlow(this.scene, this.box, {required Listenable frame})
    : super(repaint: frame);

  final DeskBarsScene scene;
  final double box;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tightFor(width: box, height: box);

  @override
  void paintChildren(FlowPaintingContext context) {
    final (:x, :y, :grown, :lean) = scene.cover;
    if (grown < .02) return;
    context.paintChild(
      0,
      transform: Matrix4.translationValues(x, y, 0)
        ..rotateZ(lean)
        ..scaleByDouble(grown, grown, 1, 1)
        ..translateByDouble(-box / 2, -box / 2, 0, 1),
    );
  }

  @override
  bool shouldRepaint(DeskCoverFlow old) => old.scene != scene || old.box != box;
}
