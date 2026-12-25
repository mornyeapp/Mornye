import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/source_row.dart';

/// How lyrics read, in which language, and where they come from.
class LyricsPictures {
  LyricsPictures(this.kit) : _row = SourceRow(kit, 'lyrics source');

  final PictureCanvas kit;
  final SourceRow _row;

  PictureFacts get _facts => kit.facts;

  /// The seconds one line is sung.
  static const _beat = 3.4;
  static const _lines = PictureWords.lyrics;

  // ---- reading

  ({double size, double width})? _wrappedAt;
  final _wrapped = <int, List<List<String>>>{};

  /// The words of line [index] in rows no wider than [width].
  List<List<String>> _rows(int index, double size, double width) {
    final room = (size: size, width: width.roundToDouble());
    if (_wrappedAt != room) {
      _wrapped.clear();
      _wrappedAt = room;
    }
    return _wrapped[index % _lines.length] ??= _wrap(
      _lines[index % _lines.length],
      size,
      width,
    );
  }

  List<List<String>> _wrap(String line, double size, double width) {
    final rows = [<String>[]];
    for (final word in line.split(' ')) {
      final row = rows.last;
      final longer = [...row, word].join(' ');
      if (row.isNotEmpty && kit.widthOf(longer, size, 700) > width) {
        rows.add([word]);
      } else {
        row.add(word);
      }
    }
    return rows;
  }

  /// Lyrics sung word by word, at the size and time they are set to.
  void reading(Rect room, double open) {
    final large = kit.spring('lyrics size', _facts.lyricsScale);
    final size =
        (clamped(math.min(room.height * .15, room.width * .085), 15, 32) *
                mix(1, large, open))
            .roundToDouble();
    final margin = mix(18, 24, open);
    final width = room.width - margin * 2;
    final time = kit.now / _beat;
    final sung = time.floor();
    final along = clamped(
      (time - sung) * 1.3 -
          kit.spring('lyrics offset', _facts.lyricsOffset) * open / _beat,
    );
    final card = clamped(
      kit.flag('lyrics card', _facts.lyricLine || _facts.lockScreenLyrics),
    );
    final shaded = room.height > 170 ? card * open : 0.0;
    final leading = size * 1.16;
    double heightOf(int i) =>
        _rows(i, size, width).length * leading + size * .62;

    final scrolled = kit.spring(
      'lyrics line',
      sung.toDouble(),
      stiffness: 120,
      damping: .86,
    );
    final top = scrolled.floor();
    var y = room.top + room.height * mix(.24, .36, open) + size * .3;
    y -= (scrolled - top) * heightOf(top);
    for (var i = top; i < top + 6 && y < room.bottom + size; i++) {
      final rows = _rows(i, size, width);
      final words = rows.fold(0, (sum, row) => sum + row.length);
      var word = 0;
      for (var r = 0; r < rows.length; r++) {
        final base = y + r * leading;
        final edges =
            clamped((base - room.top - size * .75) / (size * .9)) *
            (1 - shaded * clamped((base - room.bottom + 96) / 30));
        var x = room.left + margin;
        for (final text in rows[r]) {
          final alpha = i == sung
              ? mix(.36, 1, clamped(along * words - word))
              : (i < sung ? .2 : .36);
          final color = kit.onGround.withValues(alpha: alpha * edges);
          kit.text(text, x, base, size, 700, color);
          x += kit.widthOf(text, size, 700) + size * .24;
          word++;
        }
      }
      y += heightOf(i);
    }
    if (shaded > 0) {
      kit.faded(
        shaded,
        () => _card(room, _lines[sung % _lines.length], shaded),
      );
    }
  }

  /// The small player, or the lock screen's, with the line sung now.
  void _card(Rect room, String line, double shown) {
    const height = 46.0;
    final scheme = kit.scheme;
    final width = math.min(room.width - 28, 330.0);
    final x = room.center.dx - width / 2;
    final y = room.bottom - height - 14 + (1 - shown) * 30;
    final locked = _facts.lockScreenLyrics && !kit.look.computer;
    kit
      ..box(x, y, width, height, 16, scheme.surface)
      ..cover(0, x + 24, y + 23, 16, corner: 8)
      ..rolling(
        'lyrics card',
        line,
        x + 50,
        y + 28.5,
        14.5,
        620,
        scheme.onSurface,
        maxWidth: width - 96,
      )
      ..glyph(
        locked ? Icons.lock : Icons.pause,
        x + width - 25,
        y + 23,
        20,
        scheme.onSurface,
      );
  }

  // ---- language

  String _meaningOf(
    ({String line, String sound, Map<String, String> meaning}) line,
  ) => line.meaning[_facts.translateTo] ?? line.meaning['en']!;

  /// A line in another script, how it is sung and what it means.
  void language(Rect room, double open) {
    final scheme = kit.scheme;
    final tall = room.height > 260 && room.width < 560;
    final size = clamped(room.height * (tall ? .062 : .1), 15, 28);
    final longest = PictureWords.foreignLyrics
        .map((line) => kit.widthOf(_meaningOf(line), 1, 560))
        .reduce(math.max);
    final small = math.min(
      size * .66,
      math.max(7.5, (room.width - 48) / longest),
    );
    final romanized = clamped(kit.flag('romanize', _facts.romanize));
    final first =
        clamped(kit.flag('romanized first', _facts.romanizedFirst)) * romanized;
    final translated = clamped(kit.flag('translate', _facts.translate));
    final lines = PictureWords.foreignLyrics;
    final block =
        size * (1.25 + 1.02 * romanized + 1.02 * translated) + size * .9;
    final shown = clamped(
      ((room.height - 20) / block).floorToDouble(),
      1,
      3,
    ).toInt();
    final now = (kit.now / _beat).floor() % lines.length;
    final x = room.left + 24;
    final width = room.width - 36;
    var y =
        room.top + (room.height - block * shown + size * .9) / 2 + size * .9;
    for (var i = 0; i < shown; i++) {
      final line = lines[(now + i) % lines.length];
      final alpha = i == 0 ? 1.0 : .4;
      void words(String text, double y, double size, int weight, double share) {
        kit.faded(
          share * alpha,
          () => kit.text(
            text,
            x,
            y,
            size,
            weight,
            weight == 700 ? kit.onGround : kit.onGround2,
            maxWidth: width,
          ),
        );
      }

      words(line.line, y, size, 700, 1 - first);
      words(line.sound, y, size, 700, first);
      var below = y + size * 1.02;
      words(line.sound, below, small, 560, romanized * (1 - first));
      words(line.line, below, small, 560, first);
      below += size * 1.02 * romanized;
      kit.faded(
        translated * alpha,
        () => kit.rolling(
          ('translation', i),
          _meaningOf(line),
          x,
          below,
          small,
          560,
          scheme.tertiary,
          maxWidth: width,
        ),
      );
      y += block;
    }
  }

  // ---- sources

  /// Where lyrics are looked for, in the person's order. A line travels out
  /// of the first one.
  void sources(Rect room, double open) {
    final sources = _facts.lyricsSources;
    final y = room.top + room.height * .38;
    final radius = math.min(
      math.min(room.height * .21, room.width * .14),
      70.0,
    );
    final count = SourceRow.shown(sources);
    final from =
        room.left +
        room.width * (count == 0 ? .5 : SourceRow.placeOf(0, count));

    final time = kit.now / _beat;
    final sung = time.floor();
    final share = time - sung;
    final line = _lines[sung % _lines.length];
    final size = math.min(
      clamped(room.height * .1, 13, 22),
      (room.width - 36) / kit.widthOf(line, 1, 700),
    );
    final rest = room.top + room.height * .82;
    final out = smooth(segment(share, .06, .3));
    final gone = segment(share, .86, 1);
    kit.faded(
      out * (1 - gone),
      () => kit.placed(
        mix(from, room.center.dx, out),
        mix(y, rest, out) - gone * 10,
        scale: mix(.35, 1, out),
        () => kit.text(line, 0, 0, size, 700, kit.onGround, centered: true),
      ),
    );

    final push = math.sin(clamped(share / .24) * math.pi);
    if (count == 0) {
      kit
        ..shape(
          SoftShape.cookie9,
          from,
          y,
          radius * (1 + push * .1),
          kit.scheme.primary,
          kit.now * .12,
        )
        ..glyph(Icons.lyrics, from, y, radius * .9, kit.scheme.onPrimary);
      return;
    }
    _row.paint(sources, room, y, radius, bump: (i) => i == 0 ? push : 0);
  }
}
