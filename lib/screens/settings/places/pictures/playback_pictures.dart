import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';

/// Sound, what comes next, the controls and the output.
class PlaybackPictures {
  PlaybackPictures(this.kit);

  final PictureCanvas kit;

  PictureFacts get _facts => kit.facts;

  /// How loud a song is at bar [i] of it, .34 to 1.
  static double _beat(int i, double time) =>
      .34 +
      .66 *
          (math.sin(i * 1.7 + time * 2.7) * math.sin(i * .63 - time * 1.6 + 2))
              .abs();

  // ---- sound

  final _gains = List.filled(PictureFacts.equalizerPoints, 1.0);

  /// Reads how much taller each part of the sound stands, from its real gain.
  void _readEqualizer() {
    final curve = _facts.equalizer;
    for (var i = 0; i < _gains.length; i++) {
      final gain = i < curve.length ? curve[i] : 0.0;
      _gains[i] = kit.spring((
        'equalizer',
        i,
      ), clamped(1 + gain * .065, .35, 1.7));
    }
  }

  double _gainAt(double along) {
    final at = clamped(along) * (_gains.length - 1);
    final i = math.min(_gains.length - 2, at.floor());
    return mix(_gains[i], _gains[i + 1], smooth(at - i));
  }

  /// Three songs as one row of bars, shaped by the equalizer and as loud as
  /// each other when the app keeps them so.
  void sound(Rect room, double open) {
    _readEqualizer();
    final scheme = kit.scheme;
    final margin = mix(18, 24, open);
    final width = clamped(room.width / 40, 7, 10);
    final step = width * 1.62;
    final count = math.max(
      3,
      ((room.width - margin * 2 + step - width) / step).floor(),
    );
    final left = room.center.dx - (count * step - step + width) / 2;
    final pitch = kit.spring('pitch', _facts.pitch);
    final middle =
        room.top + room.height * mix(.56, .5, open) - pitch * 1.6 * open;
    final level = kit.flag('same loudness', _facts.sameLoudness);
    final spatial = clamped(kit.flag('spatial', _facts.spatial));
    final tall = math.min(room.height * .4, 150.0);
    for (var i = 0; i < count; i++) {
      final along = i / (count - 1);
      final song = math.min(2, (along * 3).floor());
      final own = switch (song) {
        0 => 1.0,
        1 => .38,
        _ => .68,
      };
      final loud = mix(1, mix(own, 1, level), open);
      final height = math.max(
        width,
        tall * _gainAt(along) * _beat(i, kit.soundTime) * loud * 1.25,
      );
      final x = left + i * step;
      final color = song == 1
          ? Color.lerp(scheme.primary, scheme.tertiary, open)!
          : scheme.primary;
      if (spatial > .01) {
        kit.box(
          x - 1,
          middle - height * (.5 + .22 * spatial),
          width + 2,
          height * (1 + .44 * spatial),
          9,
          color.withValues(alpha: .24 * spatial),
        );
      }
      kit.box(x, middle - height / 2, width, height, width / 2, color);
    }
  }

  // ---- up next

  /// The end of one song and the start of the next: apart, joined or mixed.
  /// Quiet bars after the last one are the songs autoplay adds.
  void upNext(Rect room, double open) {
    final scheme = kit.scheme;
    const bar = 6.0;
    const step = 10.0;
    const every = 6.0;
    final left = room.left + 22;
    final width = room.width - 44;
    final mixed = kit.spring('mix', _facts.mix);
    final mixing = clamped(kit.flag('mixing', _facts.mix > 0));
    final gap =
        clamped(kit.flag('gap', !_facts.gapless && _facts.mix == 0)) *
        width *
        .07;
    final overlap = width * .34 * mixed;
    final blend = math.max(1, overlap);
    final more = clamped(kit.flag('autoplay', _facts.autoplay));
    final change = left + width * .5;
    final end = left + width - width * .16 * more;
    final middle = room.top + room.height * .55;
    final half = math.min(room.height * .3, 88.0);
    final head = mix(left + 10, left + width - 10, kit.now % every / every);

    double loud(int i) => mix(
      _beat(i, 3) * .85 + .1,
      .5 + .5 * math.cos(i * fullTurn / 4),
      mixing * .8,
    );

    void draw(double x, double share, double level, Color color, double near) {
      if (share <= .02) return;
      final height = math.max(bar, half * 2 * share * level * near);
      kit.box(x - bar / 2, middle - height / 2, bar, height, 3, color);
    }

    final count = ((width + 4) / step).floor();
    for (var i = 0; i < count; i++) {
      final x = left + i * step + 3;
      final away = (x - head) / 26;
      final near = 1 + math.exp(-away * away) * .25;
      final first = clamped((change - gap / 2 + overlap / 2 - x) / blend);
      final second = clamped((x - change - gap / 2 + overlap / 2) / blend);
      final both = overlap > 4 && first > 0 && second > 0;
      draw(
        x,
        first,
        loud(i),
        scheme.primary.withValues(alpha: both ? .85 : 1),
        near,
      );
      if (x < end) {
        draw(
          x,
          second,
          loud(i + 40),
          scheme.tertiary.withValues(alpha: both ? .8 : 1),
          near,
        );
      } else if (x > end + step * .8 && more > .02) {
        draw(
          x,
          1,
          loud(i + 80),
          kit.onGround.withValues(alpha: .32 * more),
          near,
        );
      }
    }
    kit
      ..line(
        Offset(head, middle - half - 10),
        Offset(head, middle + half + 10),
        2.5,
        kit.onGround,
      )
      ..dot(head, middle - half - 10, 5, kit.onGround);

    if (room.height <= 150) return;
    final side = math.min(room.height * .085, 30.0);
    final top = math.max(
      room.top + 14 + side,
      middle - half * 1.25 - side - 22,
    );
    final here = clamped((head - change) / 30 + .5);
    void song(int index, double x, double round) => kit.cover(
      index,
      x,
      top,
      side,
      corner: side * .4,
      round: round,
      turn: kit.now * .3,
    );
    song(0, left + side, 1 - here);
    song(1, change + side + 4, here);
  }

  // ---- controls

  static const _skips = [5, 10, 15, 30, 45, 60];

  /// The player's buttons with how far each skip goes.
  void controls(Rect room, double open) {
    final scheme = kit.scheme;
    final size = math.min(math.min(room.height * .2, room.width * .13), 54.0);
    final middle = room.center;
    final reach = math.min(room.width * .3, 122.0);
    _skip(-1, _facts.skipBack, middle, reach, size);
    _skip(1, _facts.skipForward, middle, reach, size);
    final beat = _facts.haptics
        ? math.max(0, math.sin(kit.now * 7)) * .07
        : 0.0;
    kit
      ..shape(
        SoftShape.cookie9,
        middle.dx,
        middle.dy,
        size * 1.24 * (1 + beat),
        scheme.primary,
        kit.now * .3,
      )
      ..glyph(Icons.pause, middle.dx, middle.dy, size * 1.1, scheme.onPrimary);
    final resume = kit.flag('headphones', _facts.headphonesResume);
    kit.faded(
      resume,
      () => kit.glyph(
        Icons.headphones,
        middle.dx,
        middle.dy - size * 2.05 + (1 - resume) * 14,
        size * .66,
        kit.onGround,
      ),
    );
  }

  void _skip(int side, int seconds, Offset middle, double reach, double size) {
    final turns = math.max(0, _skips.indexOf(seconds));
    final x = middle.dx + side * reach;
    final y = middle.dy;
    kit
      ..dot(x, y, size, kit.scheme.surface.withValues(alpha: .6))
      ..glyph(
        Icons.replay,
        x,
        y - size * .02,
        size * 1.72,
        kit.onGround,
        turn: kit.spring(
          ('skip', side),
          turns * fullTurn * side,
          stiffness: 60,
          damping: .8,
        ),
        mirrored: side > 0,
      )
      ..rolling(
        ('skip', side),
        '$seconds',
        x,
        y + size * .24,
        size * .44,
        720,
        kit.onGround,
        centered: true,
      );
  }

  // ---- output

  /// The song on its way to the headphones: through the system's mixer it
  /// arrives in steps, sent directly it stays as it is.
  void output(Rect room, double open) {
    final scheme = kit.scheme;
    final choice = _facts.hasDirectOutput;
    final direct = kit.flag('direct', _facts.directOutput || !choice);
    final y = room.top + room.height * .46;
    final size = math.min(room.height * .19, room.width * .135);
    final from = room.left + room.width * .16 + 6;
    final to = room.left + room.width * .84 - 6;
    final middle = (from + to) / 2;

    final path = Path();
    for (var x = from; x <= to; x += 1.5) {
      final step = x > middle ? mix(13, .5, clamped(direct)) : .5;
      final at = step > 2 ? (x / step).floor() * step : x;
      final edge = math.min(1, math.min((x - from) / 30, (to - x) / 30));
      final dy = math.sin(at / 17 - kit.now * 4) * size * .42 * edge;
      x == from ? path.moveTo(x, y + dy) : path.lineTo(x, y + dy);
    }
    kit
      ..stroke(path, mix(5, 8, clamped(direct)), scheme.primary)
      ..faded(1 - direct * 1.5, () {
        final words = _facts.words.mixer;
        final free = to - from - size * 2;
        final named = kit.widthOf(words, 14.5, 640) + 24;
        final top = y - direct * 60;
        // In a small tile the box has no room for its name.
        if (free < named + 36) {
          final half = clamped(free * .24, 8, 18);
          kit
            ..box(
              middle - half,
              top - half,
              half * 2,
              half * 2,
              half * .7,
              scheme.surface,
            )
            ..glyph(Icons.tune, middle, top, half * 1.3, scheme.onSurface);
          return;
        }
        final width = math.min(named + 24, free - 30);
        kit
          ..box(middle - width / 2, top - 19, width, 38, 14, scheme.surface)
          ..text(
            words,
            middle,
            top + 5,
            14.5,
            640,
            scheme.onSurface,
            centered: true,
            maxWidth: width - 16,
          );
      });
    final around = clamped(kit.flag('around', !choice && _facts.spatial));
    for (var i = 0; i < 3 && around > .01; i++) {
      final along = (i / 3 + kit.now * .25) % 1;
      kit.dot(
        to,
        y,
        size * (1 + along * .8),
        scheme.primary.withValues(alpha: .26 * (1 - along) * around),
      );
    }
    kit
      ..cover(0, from, y, size, round: 1, turn: kit.now * .25)
      ..shape(SoftShape.clover, to, y, size, scheme.surface, -kit.now * .2)
      ..glyph(Icons.headphones, to, y, size * .96, scheme.onSurface);
    if (choice) {
      final words = _facts.words;
      kit.caption(
        room,
        open,
        'output',
        _facts.directOutput ? words.outputDirect : words.outputMixed,
      );
    }
  }
}
