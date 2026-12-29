import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';

/// What the app shows outside its window: a run of downloads and the notice
/// it ends with, as they are set now.
class OutsidePictures {
  OutsidePictures(this.kit);

  final PictureCanvas kit;

  OutsideLook get _look => kit.facts.outside;

  static const _songs = 5;
  static const _shapes = [
    SoftShape.cookie9,
    SoftShape.flower,
    SoftShape.clover,
    SoftShape.puff,
    SoftShape.cookie4,
  ];

  /// How wide the notices are drawn at their own size.
  static const _width = 340.0;
  static const _progress = 98.0;
  static const _chip = 32.0;

  void outside(Rect room, double open) {
    final scheme = kit.scheme;
    // Only a phone or tablet has a count in its status bar.
    final counted = kit.flag(
      'outside chip',
      !kit.look.computer && _look.count != OutsideCount.off,
    );
    final told = kit.flag('outside told', _look.downloads);
    final pictured = kit.flag('outside pictured', _look.pictures);
    final done = mix(62, 124, pictured);
    final all = (_chip + 10) * counted + _progress + (done + 10) * told;

    final scale = clamped(
      math.min(room.width / (_width + 32), room.height / (all + 26)),
      .3,
      1.35,
    );
    kit.placed(room.center.dx, room.center.dy, scale: scale, () {
      var y = -all / 2;
      // Where the run is, in songs; it starts over once all are there.
      final at = (kit.now * .2 + 3.1) % _songs;
      if (counted > .01) {
        kit.faded(counted, () => _count(y + _chip / 2, at));
      }
      y += (_chip + 10) * counted;
      kit.box(-_width / 2, y, _width, _progress, 26, scheme.surface);
      _run(y, at);
      y += _progress + 10;
      if (told > .01) {
        kit.faded(told, () {
          kit.box(-_width / 2, y, _width, done, 26, scheme.surface);
          _result(y, pictured);
        });
      }
    });
  }

  double _along(double x) => kit.isRtl ? _width / 2 - x : x - _width / 2;

  /// The status bar's pill: the running cover and how far the run is.
  void _count(double y, double at) {
    final scheme = kit.scheme;
    final percent = _look.count == OutsideCount.percent;
    final words = percent
        ? '${(at / _songs * 100).floor()}%'
        : '${at.floor() + 1}/$_songs';
    final wide = kit.spring(
      'outside chip width',
      percent ? 88 : 76,
      stiffness: 260,
      damping: .9,
    );
    kit.box(-wide / 2, y - _chip / 2, wide, _chip, _chip / 2, scheme.surface);
    final side = kit.isRtl ? -1 : 1;
    _cover(at.floor(), side * (18 - wide / 2), y, 10.5);
    final middle = side * 11.0;
    if (percent) {
      kit
        ..forgetText('outside count')
        ..text(words, middle, y + 5, 14, 680, scheme.onSurface, centered: true);
    } else {
      kit.rolling(
        'outside count',
        words,
        middle,
        y + 5,
        14,
        680,
        scheme.onSurface,
        centered: true,
      );
    }
  }

  /// The song that is being saved, over a line of a piece for each.
  void _run(double y, double at) {
    final scheme = kit.scheme;
    final i = at.floor();
    final into = at - i;
    final came = smooth(into * 7);
    final x = _along(46);
    if (came < 1) _cover((i + _songs - 1) % _songs, x, y + 38, 25);
    kit.faded(came, () => _cover(i, x, y + 38, 25 * mix(.8, 1, came)));

    final words = kit.facts.words;
    final song = kit.songAt(i);
    final title = song?.title ?? '';
    final artist = song?.artist ?? '';
    kit.faded(came, () {
      _words(
        title.isEmpty ? words.exampleTitle : title,
        84,
        y + 34,
        16,
        680,
        scheme.onSurface,
      );
      _words(
        artist.isEmpty ? words.exampleArtist : artist,
        84,
        y + 54,
        13.5,
        460,
        scheme.onSurfaceVariant,
      );
    });

    const start = 18.0;
    const gap = 4.0;
    const long = (_width - start * 2 - gap * (_songs - 1)) / _songs;
    const thick = 8.0;
    final line = y + 78;
    // The line empties softly before the next run.
    final there = smooth(math.min(at, _songs - at) * 5);
    for (var piece = 0; piece < _songs; piece++) {
      final left = start + piece * (long + gap);
      _bar(left, line, long, thick, scheme.surfaceContainerHighest);
      final share = clamped(at - piece);
      if (share <= 0) continue;
      kit.faded(there, () {
        final filled = math.max(thick, long * share);
        _bar(left, line, filled, thick, _tone(piece));
      });
    }
    final tracker = start + i * (long + gap) + long * into;
    kit.dot(_along(tracker), line, 12.5, scheme.surface);
    _cover(i, _along(tracker), line, 10.5);
  }

  /// What the run came to, with its covers when they are wanted.
  void _result(double y, double pictured) {
    final scheme = kit.scheme;
    final x = _along(36);
    kit
      ..shape(SoftShape.cookie9, x, y + 31, 17, scheme.primary)
      ..mark(x, y + 31, 14, scheme.onPrimary);
    _words(
      kit.facts.words.downloaded(_songs),
      64,
      y + 36,
      15,
      660,
      scheme.onSurface,
    );
    if (pictured < .02) return;
    for (var i = 0; i < _songs; i++) {
      final shown = smooth(pictured * 1.6 - i * .12);
      _cover(i, _along(42 + i * 64.0), y + 88, 26 * shown);
    }
  }

  Color _tone(int index) {
    final scheme = kit.scheme;
    final own = switch (index % 5) {
      0 => scheme.primary,
      1 => scheme.tertiary,
      2 => scheme.secondary,
      3 => Color.lerp(scheme.primary, scheme.tertiary, .5)!,
      _ => Color.lerp(scheme.tertiary, scheme.secondary, .5)!,
    };
    return Color.lerp(
      scheme.primary,
      own,
      clamped(kit.flag('outside colors', _look.coverColors)),
    )!;
  }

  void _bar(double left, double y, double width, double thick, Color color) =>
      kit.box(
        _along(kit.isRtl ? left + width : left),
        y - thick / 2,
        width,
        thick,
        thick / 2,
        color,
      );

  /// The cover at [index], cut as covers are outside the app.
  void _cover(int index, double x, double y, double half) {
    final cut = _look.cut;
    final shape = switch (cut) {
      OutsideShape.circle => SoftShape.circle,
      _ => _shapes[index % _shapes.length],
    };
    kit.cover(
      index,
      x,
      y,
      half,
      corner: half * .42,
      round: clamped(
        kit.flag(('outside cut', index), cut != OutsideShape.rounded),
      ),
      outline: kit.morph(('outside shape', index), shape),
    );
  }

  void _words(
    String text,
    double x,
    double y,
    double size,
    int weight,
    Color color,
  ) {
    final room = _width - x - 18;
    final left = kit.isRtl
        ? _along(x) - math.min(kit.widthOf(text, size, weight), room)
        : _along(x);
    kit.text(text, left, y, size, weight, color, maxWidth: room);
  }
}
