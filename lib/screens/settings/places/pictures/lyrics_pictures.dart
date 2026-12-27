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

  late final _tile = _ReadingLayout(kit);
  late final _head = _ReadingLayout(kit);

  static double _size(Size room) =>
      clamped(math.min(room.height * .15, room.width * .085), 15, 32);

  /// Lyrics sung word by word, at the size and time they are set to.
  void reading(Rect room, double open, {Size? tile, Size? head}) {
    final large = kit.spring('lyrics size', _facts.lyricsScale);
    final size = _size(room.size) * mix(1, large, open);
    final margin = mix(18, 24, open);
    // Wrap only at the two resting sizes. The growing tile can cross the
    // same line break several times, especially as the press releases.
    final leave = smooth(segment(open, .04, .27));
    final change = smooth(segment(open, .27, .68));
    final arrive = smooth(segment(open, .68, .89));
    final from = tile ?? head ?? room.size;
    final to = head ?? room.size;
    if (arrive < 1) _tile.fit((from.width - 36) / _size(from));
    if (leave > 0) {
      final target = _facts.lyricsScale;
      _head.resize((to.width - 48) / (_size(to) * target), large, target);
    }
    final start = arrive < 1 ? _tile : _head;
    final end = leave > 0 ? _head : _tile;
    final time = kit.now / _beat;
    final sung = time.floor();
    final along = clamped(
      (time - sung) * 1.3 -
          kit.spring('lyrics offset', _facts.lyricsOffset) * open / _beat,
    );
    final card = clamped(
      kit.flag('lyrics card', _facts.lyricLine || _facts.lockScreenLyrics),
    );
    final shaded = smooth(segment(room.height, 150, 190)) * card * open;
    final leading = size * 1.16;
    double heightOf(int i) =>
        (1 + mix(start.line(i).last.row, end.line(i).last.row, change)) *
            leading +
        size * .62;

    final scrolled = kit.spring(
      'lyrics line',
      sung.toDouble(),
      stiffness: 120,
      damping: .86,
    );
    final top = scrolled.floor();
    var y = room.top + room.height * mix(.24, .36, open) + size * .3;
    y -= (scrolled - top) * heightOf(top);
    // Keep native text at both resting sizes and on low density screens,
    // where downsampling a mask can thin out the small letters.
    final resizing = open < 1 || large != _facts.lyricsScale;
    final atlas = open > 0 && resizing && kit.look.pixelRatio >= 2
        ? kit.type.movingWords(_lines, 700)
        : null;
    for (var i = top; i < top + 6 && y < room.bottom + size; i++) {
      final words = start.line(i);
      final next = end.line(i);
      for (final (index, word) in words.indexed) {
        final alpha = i == sung
            ? mix(.36, 1, clamped(along * words.length - index))
            : i < sung
            ? mix(1, .2, smooth(scrolled - i))
            : .36;
        final target = next[index];
        // Make room before bringing a word onto a different row. Words
        // staying on the row slide together, with just one copy in ink.
        final sameRow = word.row == target.row;
        final shown = sameRow
            ? mix(word.shown, target.shown, change)
            : word.shown * (1 - leave) + target.shown * arrive;
        if (shown == 0) continue;
        final base = y + (arrive > 0 ? target.row : word.row) * leading;
        // A wrapped line may extend several rows below the clip. Leave
        // room for tall ascenders and the one-pixel inset of the tile.
        if (base > room.bottom + size * 1.5 + 1) continue;
        final edges =
            clamped((base - room.top - size * .75) / (size * .9)) *
            (1 - shaded * clamped((base - room.bottom + 96) / 30));
        final color = kit.onGround.withValues(alpha: alpha * edges * shown);
        final x = room.left + margin + mix(word.x, target.x, change) * size;
        if (atlas == null) {
          kit.text(word.text, x, base, size, 700, color);
        } else {
          atlas.add(word.text, x, base, size, kit.wordInk(color));
        }
      }
      y += heightOf(i);
    }
    atlas?.paint(kit.canvas);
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
    final tall =
        smooth(segment(room.height, 226, 320)) *
        (1 - smooth(segment(room.width, 480, 640)));
    final size = clamped(room.height * mix(.1, .062, tall), 15, 28);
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
    // Centre the block continuously as a new line comes into view.
    final space = (room.height - 20) / block;
    final shown =
        1 + smooth(segment(space, 1.7, 2)) + smooth(segment(space, 2.7, 3));
    final now = (kit.now / _beat).floor() % lines.length;
    final x = room.left + 24;
    final width = room.width - 36;
    var y =
        room.top + (room.height - block * shown + size * .9) / 2 + size * .9;
    for (var i = 0; i < shown; i++) {
      final line = lines[(now + i) % lines.length];
      final alpha = i == 0 ? 1.0 : .4 * clamped(shown - i);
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

typedef _ReadingWord = ({String text, double row, double x, double shown});

/// Positions in em so the same words can follow the type size every frame.
class _ReadingLayout {
  _ReadingLayout(this._kit);

  final PictureCanvas _kit;
  final _lines = <int, List<_ReadingWord>>{};
  (String?, TextDirection)? _font;
  double _width = 0;

  // The slider can change its mind before the size spring has settled.
  // Keep the last positions and ink, and wrap only at the requested size.
  Map<int, List<_ReadingWord>> _before = const {};
  final _moving = <int, List<_ReadingWord>>{};
  double _scale = 1;
  double _from = 1;
  double _target = 1;
  double _progress = 1;

  void resize(double width, double scale, double target) {
    if (_target != target) {
      _before = scale == target ? const {} : {..._lines, ..._moving};
      _from = _scale;
      _target = target;
    }
    fit(width);
    _scale = scale;
    if (_moving.isNotEmpty) _moving.clear();
    if (_before.isEmpty) return;
    _progress = _from == target ? 1 : segment(scale, _from, target);
    if (_progress == 1) _before = const {};
  }

  void fit(double width) {
    final font = (_kit.look.fontFamily, _kit.look.textDirection);
    if (_font == font && _width == width) return;
    _font = font;
    _width = width;
    _lines.clear();
  }

  List<_ReadingWord> line(int index) {
    final i = index % PictureWords.lyrics.length;
    final words = _lines[i] ??= _wrap(PictureWords.lyrics[i]);
    final before = _before[i];
    if (before == null) return words;
    return _moving[i] ??= _resize(before, words);
  }

  List<_ReadingWord> _resize(
    List<_ReadingWord> before,
    List<_ReadingWord> after,
  ) {
    // The size spring already eases this slide. Use most of its travel
    // for words moving along a row, with a short fade at either end.
    final leave = smooth(segment(_progress, 0, .12));
    final change = segment(_progress, .12, .88);
    final arrive = smooth(segment(_progress, .88, 1));
    return [
      for (final (i, word) in before.indexed)
        (
          text: word.text,
          row: mix(word.row, after[i].row, change),
          x: mix(word.x, after[i].x, change),
          shown: word.row == after[i].row
              ? mix(word.shown, 1, _progress)
              : word.shown * (1 - leave) + arrive,
        ),
    ];
  }

  List<_ReadingWord> _wrap(String line) {
    final words = <_ReadingWord>[];
    var x = 0.0;
    var row = 0.0;
    var phrase = '';
    for (final text in line.split(' ')) {
      final longer = phrase.isEmpty ? text : '$phrase $text';
      if (phrase.isNotEmpty && _kit.widthOf(longer, 1, 700) > _width) {
        row++;
        x = 0;
        phrase = text;
      } else {
        phrase = longer;
      }
      words.add((text: text, row: row, x: x, shown: 1));
      x += _kit.widthOf(text, 1, 700) + .24;
    }
    return words;
  }
}
