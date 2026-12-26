part of 'shelf_picture.dart';

/// Made-up songs for the picture, each with its cover.
const _songs = [
  ('Night Shift', 'Northern Parade'),
  ('Tide Tables', 'Juniper Hollow'),
  ('Low Orbit', 'Aurora Lane'),
  ('Postcards', 'Mira Solen'),
  ('Kitchen Songs', 'Copper Fields'),
  ('Good Weather', 'Sunday Atlas'),
  ('Second Set', 'The Lantern Club'),
  ('Quarter Past', 'Odessa Finch Trio'),
  ('Starlight Road', 'Daon'),
  ('Night Signals', 'Aurora Lane'),
];

/// What some of them were called before their name was found.
const _files = [
  'track_07.mp3',
  'AUD-0042.m4a',
  'unknown (3).flac',
  '01 - rip.mp3',
  'new song.mp3',
  'untitled.flac',
];

/// One frame of the picture: where the cards stand in [room] and what is
/// written beside them.
class _Stage {
  _Stage(
    this.picture,
    this.canvas,
    this.room,
    this.tones,
    this.target,
    this.aside,
  ) : ability = picture._ability,
      time = picture._time(picture._ability),
      awake = picture._still
          ? picture._wake()
          : picture._awakeNow.value.clamp(0.0, 1.0),
      first = picture._only == null
          ? 0
          : picture._slots.indexWhere((s) => s.key == picture._only) * 3 + 3;

  final ShelfPicture picture;
  final Canvas canvas;
  final Size room;
  final ShelfTones tones;

  /// The colours the picture ends in, for words, which lay out once for
  /// each colour.
  final ShelfTones target;
  final ExtensionAbility? ability;
  final double time;
  final double awake;

  /// The room a button over the picture takes at its top left corner.
  final double aside;

  /// The song the picture starts with: another one for each extension.
  final int first;

  double get w => room.width;
  double get h => room.height;
  bool get _tall => h > 420;

  int _song(int index) => (first + index) % _songs.length;
  int _phase(double period) => (time / period).floor();
  double _along(double period) => time / period - _phase(period);

  void arrange(int index, _Card card) {
    switch (ability) {
      case null:
        _icons(index, card);
      case ExtensionAbility.songs:
        _download(index, card);
      case ExtensionAbility.lyrics:
        _read(index, card);
      case ExtensionAbility.fresh:
        _chart(index, card);
      case ExtensionAbility.names:
        _rename(index, card);
      case ExtensionAbility.lists:
        _bringOver(index, card);
    }
  }

  /// Past the edge, for a card an arrangement has no use for.
  void _away(int index, _Card card) {
    final angle = index * 2.4 + .6;
    card
      ..x = w / 2 + math.cos(angle) * w * .85
      ..y = h / 2 + math.sin(angle) * h * .95
      ..size = 44
      ..angle = angle
      ..alpha = 0
      ..order = -1;
  }

  late final (int rows, double size, double gap) _rows = () {
    final count = picture._slots.length;
    var best = (1, h - 18, 10.0);
    for (var rows = 1; rows <= 4; rows++) {
      final gap = (h * .05).clamp(10.0, 16.0);
      final size = (h - 18 - gap * (rows - 1)) / rows;
      if (rows > 1 && count ~/ rows * (size + gap) < w + size - 6) break;
      best = (rows, size, gap);
    }
    return best;
  }();

  late final double _mostFocus = picture._focus.values.fold(
    0,
    (most, spring) => math.max(most, spring.value),
  );

  /// Rows of icons that drift past each other. One of them can come forward.
  void _icons(int index, _Card card) {
    final (rows, size, gap) = _rows;
    final slot = picture._slots[index];
    final count = picture._slots.length;
    final row = index % rows;
    final inRow = ((count - row) / rows).ceil();
    final pitch = math.max(size + gap, (w + size + gap) / inRow);
    final loop = inRow * pitch;
    final way = row.isOdd ? -1 : 1;
    final focus = (picture._focus[slot.key]?.value ?? 0).clamp(0.0, 1.1);
    final along = index ~/ rows * pitch + row * pitch * .5 + way * time * 11;
    final fill = slot.key == null
        ? null
        : picture._fills[slot.key]?.value.clamp(0.0, 1.0);
    card
      ..x = mix(along % loop - size / 2 - gap / 2, w / 2, focus)
      ..y = mix(18 + size / 2 + row * (size + gap), h / 2 + 8, focus)
      ..size = mix(size, math.min(h * .8, w * .56), focus)
      ..alpha = mix(1, .22, (_mostFocus - focus).clamp(0.0, 1.0))
      ..face = slot.face
      ..back = slot.turned < 1 ? slot.before : null
      ..turned = slot.turned
      ..fill = fill ?? 0
      ..order = focus > .02 ? 5 : 0
      ..lift = focus.clamp(0.0, 1.0);
  }

  static const _sizes = [1.0, .62, .46, .34, .3];
  static const _places = [0.0, .81, 1.35, 1.75, 2.05];

  double get _coverSize => math.min(w * (_tall ? .66 : .54), h * .86);
  double get _coverMiddle => h / 2 + (_tall ? -28 : 6);

  /// Covers that pass by. The one in the middle fills with its colour as it
  /// downloads.
  void _download(int index, _Card card) {
    const most = 7, period = 2.9;
    if (index >= most) return _away(index, card);
    final turn = _phase(period);
    final along = _along(period);
    final place = (index - turn + 3) % most - 3;
    final at = place - smooth(segment(along, .76, 1));
    final far = at.abs();
    final near = far.floor().clamp(0, 3);
    final between = far - near;
    final large = _coverSize;
    final size = large * mix(_sizes[near], _sizes[near + 1], between);
    card
      ..x =
          w / 2 +
          at.sign *
              (large * mix(_places[near], _places[near + 1], between) +
                  far * 12)
      ..y = _coverMiddle
      ..size = size
      ..alpha = (3.4 - far).clamp(0.0, 1.0)
      ..face = _Face.cover(
        _song(index + ((turn - index + 3) / most).floor() * most),
      )
      ..fill =
          awake *
          (place < 0
              ? 1
              : place > 0
              ? 0
              : smooth(segment(along, .1, .6)))
      ..order = 3 - far
      ..lift = (1.2 - far).clamp(0.0, 1.0)
      ..place = place
      ..check = place == 0 && awake > .98
          ? segment(along, .6, .68) * (1 - segment(along, .8, .9))
          : 0;
  }

  double get _smallCover => (h * .2).clamp(50.0, 76.0);

  /// One small cover over its words.
  /// Beside a button, the song stands as high as the button does.
  double get _raised => aside * .54;

  void _read(int index, _Card card) {
    if (index > 0) return _away(index, card);
    card
      ..x = 22 + aside + _smallCover / 2
      ..y = 22 - _raised + _smallCover / 2
      ..size = _smallCover
      ..alpha = 1
      ..face = _Face.cover(_song(0))
      ..fill = awake
      ..order = 1;
  }

  /// A chart that drifts past, its numbers as high as the covers.
  void _chart(int index, _Card card) {
    final rows = _tall ? 2 : 1;
    final inRow = _tall ? 5 : 8;
    if (index >= rows * inRow) return _away(index, card);
    final row = index ~/ inRow;
    final band = (h - 30) / rows;
    final size = band * (_tall ? .76 : .74);
    final pitch = size * 1.42;
    final loop = math.max(inRow * pitch, w + size * 2);
    final along =
        index % inRow * pitch + size * 2.3 - time * (row == 0 ? 19 : 13);
    card
      ..x = along % loop - size
      ..y = 20 + band * (row + .5)
      ..size = size
      ..alpha = 1
      ..face = _Face.cover(_song(index))
      ..fill = awake
      ..order = 1
      ..number = index + 1;
  }

  /// Files going up a list. Each gets its cover and its name on the way.
  void _rename(int index, _Card card) {
    const most = 6, period = 2.7;
    if (index >= most) return _away(index, card);
    final along = _along(period);
    final rows = math.max(2, (h / 118).round());
    final high = h / rows;
    final place = (index - _phase(period)) % most - 1;
    final at = place - smooth(segment(along, .74, 1));
    final wakes = awake > .02;
    final now = place == 1;
    card
      ..x = 24 + high * .4
      ..y = 14 + high * (at + .5)
      ..size = high * .8
      ..alpha =
          (1.4 + at).clamp(0.0, 1.0) * ((rows - .4 - at) * 2.6).clamp(0.0, 1.0)
      ..face = _Face.cover(_song(index))
      ..back = _Face.note
      ..turned = !wakes || place > 1
          ? 0
          : now
          ? segment(along, .14, .34)
          : 1
      ..fill = awake
      ..order = 1
      ..named = !wakes || place > 1
          ? 0
          : now
          ? segment(along, .2, .46)
          : 1
      ..song = index;
  }

  bool get _stacked => h > w * 1.05;

  /// The two places of a playlist: how large, and where their middles are.
  late final (double size, Offset from, Offset to) _boxes = _stacked
      ? (
          math.min(w * .6, h * .43),
          Offset(w / 2, h * .26),
          Offset(w / 2, h * .765),
        )
      : (
          math.min(w * .37, h * .76),
          Offset(w * .27, h / 2 + 4),
          Offset(w * .73, h / 2 + 4),
        );

  /// Playlists of four covers that move over, one cover after another.
  void _bringOver(int index, _Card card) {
    if (index >= 8) return _away(index, card);
    const period = 5.6, gap = 6.0;
    final (size, from, to) = _boxes;
    final along = _along(period);
    final corner = index % 4;
    final mine = _phase(period) % 2 == index ~/ 4;
    final small = (size - gap) / 2;
    final wakes = awake >= .02;
    final gone = wakes && mine
        ? springAt(
            along * period - .7 - corner * .55,
            stiffness: 90,
            damping: .8,
          )
        : 0.0;
    final shift = wakes ? smooth(segment(along, .8, 1)) : 0.0;
    final share = gone.clamp(0.0, 1.0);
    final lift = math.sin(math.pi * share);
    final x = mine
        ? mix(from.dx, to.dx, gone) + shift * (w - to.dx + size)
        : mix(-size, from.dx, shift);
    final y = mine ? mix(from.dy, to.dy, gone) : from.dy;
    card
      ..x = x + (corner.isOdd ? .5 : -.5) * (small + gap)
      ..y =
          y +
          (corner > 1 ? .5 : -.5) * (small + gap) -
          (_stacked ? 0 : lift * 26)
      ..size = small
      ..angle = lift * .22
      ..alpha = 1
      ..face = _Face.cover(_song(index + 3))
      ..fill = share * awake
      ..order = share > 0 && share < .98 ? 4 : 1;
  }

  PictureType get _type => picture._type;
  Color _ink(double alpha) => _stepped(target.ink, alpha);

  /// What stands behind the cards.
  void under(double shown) {
    if (shown < .02) return;
    if (ability == ExtensionAbility.fresh) {
      for (final card in picture._cards) {
        if (card.number == 0 || card.alpha < .02) continue;
        final size = card.size * .98;
        final number = '${card.number}';
        _type.paint(
          canvas,
          number,
          card.x - card.size * .4 - _type.widthOf(number, size, 860),
          card.y + card.size * .5,
          size,
          860,
          _stepped(target.strong, shown * card.alpha * .92),
        );
      }
    } else if (ability == ExtensionAbility.lists) {
      final (size, from, to) = _boxes;
      for (final (middle, strength) in [(from, .06), (to, .13)]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: middle,
              width: size + 18,
              height: size + 18,
            ),
            const Radius.circular(24),
          ),
          Paint()..color = _faded(target.ink, strength * shown),
        );
      }
      final nudge = awake > .02 && !picture._still
          ? (.5 + .5 * math.sin(picture._clock * 2.4)) * 5 - 2
          : 0.0;
      final middle = Offset.lerp(from, to, .5)!;
      canvas
        ..save()
        ..translate(
          middle.dx + (_stacked ? 0 : nudge),
          middle.dy + (_stacked ? nudge : 0),
        );
      if (_stacked) canvas.rotate(math.pi / 2);
      _type.paintGlyph(
        canvas,
        Icons.arrow_forward,
        _stacked ? 26 : (size * .16).clamp(22.0, 34.0),
        _ink(.75 * shown),
      );
      canvas.restore();
    }
  }

  /// What stands in front of the cards.
  void over(double shown) {
    if (shown < .02) return;
    switch (ability) {
      case ExtensionAbility.songs:
        _writeSong(shown);
        _writeChecks(shown);
      case ExtensionAbility.lyrics:
        _writeLyrics(shown);
      case ExtensionAbility.names:
        _writeNames(shown);
      case null || ExtensionAbility.fresh || ExtensionAbility.lists:
        break;
    }
  }

  void _writeSong(double shown) {
    if (!_tall) return;
    final middle = picture._cards
        .where((card) => card.place == 0 && card.face?.kind == _FaceKind.cover)
        .firstOrNull;
    if (middle == null) return;
    final song = middle.face!.index;
    if (song != picture._songNow) {
      picture
        .._songBefore = picture._songNow
        .._songNow = song
        .._songSince = picture._still ? double.infinity : 0;
    }
    final y = _coverMiddle + _coverSize / 2 + 46;
    final along = segment(picture._songSince, 0, .34);
    void write(int index, double alpha, double rise) {
      if (alpha < .02) return;
      final (title, artist) = _songs[index];
      _type
        ..paint(
          canvas,
          title,
          w / 2,
          y + rise,
          25,
          700,
          _ink(alpha * shown),
          centered: true,
          maxWidth: w - 40,
        )
        ..paint(
          canvas,
          artist,
          w / 2,
          y + 27 + rise,
          17,
          500,
          _ink(alpha * shown * .72),
          centered: true,
          maxWidth: w - 40,
        );
    }

    if (along < 1) write(picture._songBefore, 1 - along * 2.2, -along * 10);
    write(song, along * 1.6 - .6, (1 - along) * 10);
  }

  void _writeChecks(double shown) {
    for (final card in picture._cards) {
      if (card.check <= 0) continue;
      final radius = (card.size * .13).clamp(16.0, 26.0) * easeOut(card.check);
      final at = Offset(
        card.x + card.size / 2 - radius * .5,
        card.y + card.size / 2 - radius * .5,
      );
      canvas
        ..drawCircle(
          at,
          radius + 5 * card.check,
          Paint()..color = _faded(tones.ground, shown),
        )
        ..drawCircle(at, radius, Paint()..color = _faded(target.strong, shown))
        ..save()
        ..translate(at.dx, at.dy);
      _type.paintGlyph(
        canvas,
        Icons.check,
        radius * 1.25,
        _stepped(target.onStrong, shown),
      );
      canvas.restore();
    }
  }

  void _writeLyrics(double shown) {
    const period = 3.0, weight = 700;
    final cover = _smallCover;
    final size = (w * .074).clamp(27.0, 42.0);
    final line = size * 1.18, gap = size * .52;
    final top = cover + 38 - _raised;
    final beside = 36 + aside + cover;
    final small = (cover * .3).clamp(16.0, 21.0);
    final (title, artist) = _songs[_song(0)];
    _type
      ..paint(
        canvas,
        title,
        beside,
        20 - _raised + cover / 2,
        small,
        660,
        _ink(shown),
        maxWidth: w - beside - 24,
      )
      ..paint(
        canvas,
        artist,
        beside,
        22 - _raised + cover / 2 + small,
        (cover * .25).clamp(14.0, 17.0),
        500,
        _ink(shown * .66),
        maxWidth: w - beside - 24,
      );
    const lines = PictureWords.lyrics;
    final wakes = awake > .02;
    final along = _along(period);
    final leaves = wakes ? smooth(segment(along, .86, 1)) : 0.0;
    final now = wakes ? _phase(period) : 0;
    List<List<String>> wrapped(int index) =>
        _wrap(lines[index % lines.length], size, weight, w - 50);
    var y = top + size * .9 - (wrapped(now).length * line + gap) * leaves;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, top - 6, w, h));
    for (var j = 0; j < 6 && y < h + size; j++) {
      final rows = wrapped(now + j);
      final words = rows.fold(0, (sum, row) => sum + row.length);
      final quiet = j == 0
          ? 1 - leaves
          : mix(1 - j * .18, 1 - (j - 1) * .18, leaves);
      var word = 0;
      for (final row in rows) {
        var x = 24.0;
        final seen = 1 - segment(y, h - size * 1.7, h + size * .2);
        for (final text in row) {
          final sung = wakes && j == 0
              ? segment(
                  along,
                  .05 + word / words * .72,
                  .05 + (word + 1) / words * .72,
                )
              : 0.0;
          final alpha = mix(.3, 1, sung * awake) * quiet * seen * shown;
          if (alpha > .02) {
            _type.paint(canvas, text, x, y, size, weight, _ink(alpha));
          }
          x += _type.widthOf('$text ', size, weight);
          word++;
        }
        y += line;
      }
      y += gap;
    }
    canvas.restore();
  }

  /// [text] in lines of words no wider than [room].
  List<List<String>> _wrap(String text, double size, int weight, double room) {
    final lines = <List<String>>[[]];
    var width = 0.0;
    for (final word in text.split(' ')) {
      final own = _type.widthOf('$word ', size, weight);
      if (lines.last.isNotEmpty && width + own > room) {
        lines.add([]);
        width = 0;
      }
      lines.last.add(word);
      width += own;
    }
    return lines;
  }

  void _writeNames(double shown) {
    for (final card in picture._cards) {
      if (card.named < 0 || card.alpha < .02) continue;
      final (title, artist) = _songs[_song(card.song)];
      final x = card.x + card.size / 2 + 18;
      final size = (card.size * .24).clamp(19.0, 27.0);
      final room = w - x - 14;
      final along = card.named;
      final alpha = card.alpha * shown;
      if (along < .5) {
        _type.paint(
          canvas,
          _files[card.song % _files.length],
          x,
          card.y + 6 - along * 14,
          size * .82,
          480,
          _ink(.55 * (1 - along * 2) * alpha),
          maxWidth: room,
        );
      }
      final known = (along * 2 - .8).clamp(0.0, 1.0);
      if (known <= 0) continue;
      final rise = (1 - known) * 12;
      _type
        ..paint(
          canvas,
          title,
          x,
          card.y - size * .12 + rise,
          size,
          700,
          _ink(known * alpha),
          maxWidth: room,
        )
        ..paint(
          canvas,
          '$artist, ${2016 + card.song * 3 % 9}',
          x,
          card.y + size * .9 + rise,
          size * .66,
          500,
          _ink(.68 * known * alpha),
          maxWidth: room,
        );
    }
  }
}
