import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_color_utilities/hct/hct.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/repo/shelf/shelf_ability.dart';
import 'package:mornye/screens/repo/shelf/shelf_icons.dart';
import 'package:mornye/screens/repo/shelf/shelf_item.dart';
import 'package:mornye/screens/repo/shelf/shelf_letter.dart';
import 'package:mornye/screens/settings/places/pictures/picture_look.dart';
import 'package:mornye/screens/settings/places/pictures/picture_type.dart';
import 'package:mornye/screens/settings/places/pictures/picture_words.dart';

part 'shelf_arrangements.dart';

/// The colours the picture is drawn in: the theme's, with their hue turned
/// for what the picture shows.
@immutable
class ShelfTones {
  const ShelfTones({
    required this.ground,
    required this.container,
    required this.ink,
    required this.strong,
    required this.onStrong,
    required this.row,
    required this.dark,
  });

  /// The tones of [scheme] on a page whose rows are [row], with the hue
  /// turned by [turn] degrees.
  factory ShelfTones.of(ColorScheme scheme, Color row, double turn) {
    Color turned(Color color) {
      if (turn == 0) return color;
      final hct = Hct.fromInt(color.toARGB32());
      return Color(
        Hct.from((hct.hue + turn) % 360, hct.chroma, hct.tone).toInt(),
      );
    }

    final dark = scheme.brightness == Brightness.dark;
    final container = turned(scheme.primaryContainer);
    return ShelfTones(
      ground: Color.lerp(row, container, dark ? .62 : .8)!,
      container: container,
      ink: turned(scheme.onPrimaryContainer),
      strong: turned(scheme.primary),
      onStrong: turned(scheme.onPrimary),
      row: row,
      dark: dark,
    );
  }

  final Color ground, container, ink, strong, onStrong, row;
  final bool dark;

  static ShelfTones lerp(ShelfTones a, ShelfTones b, double t) => t >= 1
      ? b
      : ShelfTones(
          ground: Color.lerp(a.ground, b.ground, t)!,
          container: Color.lerp(a.container, b.container, t)!,
          ink: Color.lerp(a.ink, b.ink, t)!,
          strong: Color.lerp(a.strong, b.strong, t)!,
          onStrong: Color.lerp(a.onStrong, b.onStrong, t)!,
          row: Color.lerp(a.row, b.row, t)!,
          dark: b.dark,
        );

  /// What a card without anything on it is made of.
  Color get blank => Color.lerp(container, ink, dark ? .1 : .06)!;
}

/// The colours of a card that sleeps: its own light and shade in the hue of
/// the picture, mostly given up to its ground.
class _Sleep {
  _Sleep(ShelfTones tones) {
    final hue = tones.container;
    final veil = Color.lerp(tones.container, tones.row, .25)!;
    final share = tones.dark ? .62 : .6;
    final own = 1 - share;
    final light = _lr * hue.r + _lg * hue.g + _lb * hue.b;
    _rows = [
      for (final (base, over) in [
        (hue.r, veil.r),
        (hue.g, veil.g),
        (hue.b, veil.b),
      ])
        [own * _lr, own * _lg, own * _lb, own * (base - light) + share * over],
    ];
    filter = ColorFilter.matrix([
      for (final row in _rows) ...[row[0], row[1], row[2], 0, row[3] * 255],
      0, 0, 0, 1, 0, //
    ]);
  }

  static const _lr = .3, _lg = .59, _lb = .11;

  late final List<List<double>> _rows;
  late final ColorFilter filter;

  Color of(Color color) {
    double part(List<double> row) =>
        (row[0] * color.r + row[1] * color.g + row[2] * color.b + row[3]).clamp(
          0.0,
          1.0,
        );
    return Color.from(
      alpha: color.a,
      red: part(_rows[0]),
      green: part(_rows[1]),
      blue: part(_rows[2]),
    );
  }
}

enum _FaceKind { icon, cover, blank, note }

/// What a card shows.
@immutable
class _Face {
  const _Face.icon(String this.key) : kind = _FaceKind.icon, index = 0;
  const _Face.cover(this.index) : kind = _FaceKind.cover, key = null;
  const _Face._(this.kind) : index = 0, key = null;

  static const blank = _Face._(_FaceKind.blank);
  static const note = _Face._(_FaceKind.note);

  final _FaceKind kind;
  final String? key;
  final int index;

  @override
  bool operator ==(Object other) =>
      other is _Face &&
      other.kind == kind &&
      other.key == key &&
      other.index == index;

  @override
  int get hashCode => Object.hash(kind, key, index);
}

/// One card where an arrangement, or its way to it, has it now.
class _Card {
  double x = 0, y = 0, size = 0, angle = 0, alpha = 0;

  /// How much of its colour it has: 0 asleep, 1 awake.
  double fill = 1;
  double order = 0;

  /// How far it stands off the ground.
  double lift = 0;
  _Face? face;

  /// What it turns over from, and how far it has.
  _Face? back;
  double turned = 1;
  double? backFill;

  // What the arrangements write beside it.
  int place = 0;
  double check = 0;
  int number = 0;
  double named = -1;
  int song = 0;

  void clear() {
    x = y = size = angle = alpha = order = lift = check = 0;
    fill = turned = 1;
    face = back = null;
    backFill = null;
    place = number = song = 0;
    named = -1;
  }

  void copy(_Card other) {
    x = other.x;
    y = other.y;
    size = other.size;
    angle = other.angle;
    alpha = other.alpha;
    fill = other.fill;
    order = other.order;
    lift = other.lift;
    face = other.face;
    back = other.back;
    turned = other.turned;
    backFill = other.backFill;
    place = other.place;
    check = other.check;
    number = other.number;
    named = other.named;
    song = other.song;
  }
}

/// A card's own extension: which one, and how far its icon has turned up.
class _Slot {
  String? key;
  _Face face = _Face.blank;
  _Face before = _Face.blank;

  /// Seconds since it changed, below 0 while it waits for its turn.
  double age = double.infinity;

  static const _turning = .5;
  double get turned => segment(age, 0, _turning);
  bool get settles => age < _turning;
}

/// How much of its colour an extension has. The repositories do not say how
/// much of a file is here, so it rises ever slower and ends when it is.
class _Fill {
  double value = 0;
  bool installed = false;
  bool enabled = true;
  bool busy = false;
  bool _drains = false;
  List<ExtensionAbility> abilities = const [];

  bool get finishes => !busy && value != (installed ? 1 : 0);

  void take(ShelfItem item, {required bool first}) {
    if (item.busy && !busy) _drains = installed && !first;
    installed = item.installed;
    enabled = item.enabled;
    busy = item.busy;
    abilities = item.abilities;
    if (first) value = installed && !busy ? 1 : 0;
  }

  void step(double seconds) {
    if (busy) {
      if (_drains) {
        value = math.max(0, value - seconds * 4.5);
        _drains = value > 0;
      } else {
        value += (.93 - value) * (1 - math.exp(-seconds / 2.2));
      }
      return;
    }
    _drains = false;
    final end = installed ? 1.0 : 0.0;
    value = value < end
        ? math.min(end, value + seconds * 2.6)
        : math.max(end, value - seconds * 3.4);
  }
}

/// The living picture of the Extensions page. One set of cards arranges
/// itself anew for everything an extension can bring: icons, covers that
/// download, a song with its lyrics, a chart, files that get their names,
/// playlists that move over.
class ShelfPicture {
  ShelfPicture({required this.icons, required this.covers});

  final ShelfIcons icons;
  final ShelfCovers covers;
  PictureType get _type => icons.type;

  static const _fewest = 14;
  static const _most = 28;

  final List<_Slot> _slots = [for (var i = 0; i < _fewest; i++) _Slot()];
  final Map<String, _Fill> _fills = {};
  final Map<String, StageSpring> _focus = {};
  final Map<String, StageSpring> _awake = {};
  final Map<ExtensionAbility?, double> _times = {};

  List<_Card> _cards = [];
  List<_Card>? _from;
  double _since = double.infinity;
  double _clock = 0;

  ExtensionAbility? _ability;
  String? _only;
  bool _shown = false;

  ShelfTones? _toneFrom;
  ShelfTones? _toneTo;
  double _toneSince = double.infinity;
  Object? _toneKey;
  ShelfTones? _sleepOf;
  _Sleep? _sleep;

  bool _still = false;
  bool _drifts = true;
  Size _size = Size.zero;
  Offset _origin = Offset.zero;

  /// The extension whose icon stands in front, under a pointer.
  String? hovered;

  int _songNow = 0, _songBefore = 0;
  double _songSince = double.infinity;

  ExtensionAbility? get ability => _ability;
  String? get only => _only;

  /// Sets how the picture may move and what it is written with.
  void dress({
    required String? fontFamily,
    required bool still,
    required bool drifts,
    required ColorScheme scheme,
  }) {
    _type.dress(
      PictureLook(
        scheme: scheme,
        fontFamily: fontFamily,
        computer: false,
        tablet: false,
        still: still,
        textDirection: TextDirection.ltr,
      ),
    );
    if (drifts != _drifts || still != _still) {
      _drifts = drifts;
      _still = still;
      _times.clear();
    }
  }

  /// Takes what the page lists now. True when something has to move.
  bool show(List<ShelfItem> items) {
    final first = !_shown;
    _shown = _shown || items.isNotEmpty;
    final keys = {for (final item in items) item.key};
    var changed = _fills.length != keys.length;
    _fills.removeWhere((key, _) => !keys.contains(key));
    for (final item in items) {
      final known = _fills[item.key];
      final fill = known ?? (_fills[item.key] = _Fill());
      final before = (fill.installed, fill.busy, fill.enabled);
      fill.take(item, first: known == null);
      changed = changed || before != (fill.installed, fill.busy, fill.enabled);
    }
    return _place(items, first: first) || changed;
  }

  /// Gives every extension a card of its own, which it keeps.
  bool _place(List<ShelfItem> items, {required bool first}) {
    var chosen = items;
    if (items.length > _most) {
      chosen = [
        ...items.where((item) => item.installed),
        ...items.where((item) => !item.installed),
      ].take(_most).toList();
      final kept = {for (final item in chosen) item.key};
      chosen = [
        for (final item in items)
          if (kept.contains(item.key)) item,
      ];
    }
    final wanted = {for (final item in chosen) item.key};
    final has = {for (final slot in _slots) ?slot.key};
    if (!setEquals(wanted, has)) {
      for (final slot in _slots) {
        if (!wanted.contains(slot.key)) slot.key = null;
      }
      final free = [
        for (final slot in _slots)
          if (slot.key == null) slot,
      ];
      var next = 0;
      for (final item in chosen) {
        if (has.contains(item.key)) continue;
        if (next == free.length) {
          free.add(_Slot());
          _slots.add(free.last);
        }
        free[next++].key = item.key;
      }
    }
    return _turnUp(at: first && _still ? double.infinity : 0);
  }

  /// Turns up the cards whose icon has come or gone.
  bool _turnUp({double at = 0}) {
    var order = 0;
    for (final slot in _slots) {
      final icon = slot.key == null ? null : icons[slot.key!];
      final face = icon == null || icon.pending
          ? _Face.blank
          : _Face.icon(slot.key!);
      if (face == slot.face) continue;
      slot
        ..before = slot.face
        ..face = face
        ..age = _still || at.isInfinite ? double.infinity : -.06 * order++;
    }
    return order > 0;
  }

  /// Icons may have come since. True when a card has to turn.
  bool refresh() => _turnUp();

  /// Shows [ability] of everything, or of the extension called [only].
  /// Without an ability it shows the icons.
  bool arrange(ExtensionAbility? ability, {String? only}) {
    if (ability == _ability && only == _only) return false;
    final flies = !_still && _cards.isNotEmpty;
    _from = flies ? [for (final card in _cards) _Card()..copy(card)] : null;
    _since = flies ? 0 : double.infinity;
    _ability = ability;
    _only = only;
    if (ability != null) _times.remove(ability);
    return true;
  }

  /// Draws in the colours of [scheme] from now on, on a page whose rows are
  /// [row]. True when they differ from the ones before.
  bool paintWith(ColorScheme scheme, Color row) {
    final turn = _only == null ? _ability?.hueTurn ?? 0.0 : 0.0;
    final key = (scheme, row, turn);
    if (key == _toneKey) return false;
    final fresh = _toneKey == null;
    _toneFrom = _toneTo == null ? null : _tones;
    _toneTo = ShelfTones.of(scheme, row, turn);
    _toneSince = fresh || _still ? double.infinity : 0;
    _toneKey = key;
    return true;
  }

  static const _toneTime = .55;

  ShelfTones get _tones {
    final from = _toneFrom;
    return from == null || _toneSince >= _toneTime
        ? _toneTo!
        : ShelfTones.lerp(from, _toneTo!, smooth(_toneSince / _toneTime));
  }

  /// Seconds that the picture has moved.
  double get clock => _clock;

  /// How much of the extension called [key] is here, from 0 to 1.
  double fillOf(String key) => _fills[key]?.value.clamp(0.0, 1.0) ?? 0;

  /// Whether something moves that needs every frame.
  bool get isSettling =>
      !_still &&
      (_since < 1.5 ||
          _toneSince < _toneTime ||
          _slots.any((slot) => slot.settles) ||
          _fills.values.any((fill) => fill.finishes) ||
          _focus.values.any((spring) => !spring.isResting) ||
          _awake.values.any((spring) => !spring.isResting));

  /// Whether an extension is on its way, which its colour shows.
  bool get isFilling => !_still && _fills.values.any((fill) => fill.busy);

  /// Whether the picture may stop here: it never freezes half way through
  /// what it shows.
  bool get mayRest {
    final ability = _ability;
    if (!_drifts || ability == null || _wake() < .02) return true;
    final period = _periods[ability];
    if (period == null) return true;
    final along = (_time(ability) / period.$1) % 1;
    return along >= period.$2 && along < period.$2 + .07;
  }

  static const _periods = {
    ExtensionAbility.songs: (2.9, .7),
    ExtensionAbility.lyrics: (3.0, .5),
    ExtensionAbility.names: (2.7, .56),
    ExtensionAbility.lists: (5.6, .7),
  };

  /// Seconds into what an arrangement shows. Without drift it stands where
  /// the most of it can be seen.
  double _time(ExtensionAbility? ability) {
    if (_drifts && !_still) return _times[ability] ?? 0;
    final period = _periods[ability];
    return period == null ? 0 : period.$1 * period.$2;
  }

  double _wake() {
    if (_fills[_only] case final fill?) {
      return fill.enabled || fill.busy ? fill.value : 0;
    }
    if (_only != null) return 0;
    var most = 0.0;
    for (final fill in _fills.values) {
      if (_ability != null && !fill.abilities.contains(_ability)) continue;
      if (!fill.enabled && !fill.busy) continue;
      most = math.max(most, fill.value);
    }
    return most;
  }

  StageSpring get _awakeNow => _awake[_only ?? _ability?.name ?? ''] ??=
      StageSpring(_wake(), stiffness: 60, damping: 1);

  /// Moves everything on by [seconds]; [drift] slows what only drifts.
  void step(double seconds, {required double drift}) {
    if (_still || seconds.isInfinite) {
      _since = _toneSince = _songSince = double.infinity;
      _from = null;
      for (final slot in _slots) {
        slot.age = double.infinity;
      }
      for (final fill in _fills.values) {
        fill.value = fill.installed ? 1 : 0;
      }
      for (final spring in [..._focus.values, ..._awake.values]) {
        spring.step(double.infinity);
      }
      _aim();
      return;
    }
    _clock += seconds;
    _since += seconds;
    _toneSince += seconds;
    _songSince += seconds;
    for (final slot in _slots) {
      slot.age += seconds;
    }
    for (final fill in _fills.values) {
      fill.step(seconds);
    }
    _aim();
    for (final spring in _focus.values) {
      spring.step(seconds);
    }
    final wake = _wake();
    final awake = _awakeNow;
    if (wake > 0 && wake < 1) {
      awake.jump(wake);
    } else {
      awake
        ..target = wake
        ..step(seconds);
    }
    final ability = _ability;
    var time = (_times[ability] ?? 0);
    time += seconds * drift * (ability == null ? 1 : mix(.55, 1, awake.value));
    if (_periods.containsKey(ability) && awake.value < .02) {
      time = math.min(time, .1);
    }
    _times[ability] = time;
  }

  /// The icon that installs, or the one under the pointer, comes forward.
  void _aim() {
    final only = _only;
    String? front;
    if (_ability == null) {
      front =
          only ??
          _fills.entries
              .where((entry) => entry.value.busy && !entry.value.installed)
              .map((entry) => entry.key)
              .lastOrNull ??
          hovered;
    }
    if (front != null) {
      _focus[front] ??= StageSpring(
        _still ? 1 : 0,
        stiffness: 150,
        damping: .84,
      );
    }
    for (final MapEntry(:key, value: spring) in _focus.entries) {
      spring.target = key == front ? 1 : 0;
      if (_still) spring.jump(spring.target);
    }
    _focus.removeWhere((_, spring) => spring.isResting && spring.value == 0);
  }

  /// The extension whose icon is at [point] of the picture last drawn.
  String? keyAt(Offset point) {
    if (_ability != null) return null;
    final at = point - _origin;
    if (!(Offset.zero & _size).contains(at)) return null;
    String? found;
    var order = double.negativeInfinity;
    for (final (index, card) in _cards.indexed) {
      if (index >= _slots.length || card.alpha < .5) continue;
      if (_slots[index].face.kind != _FaceKind.icon || card.order < order) {
        continue;
      }
      final half = card.size / 2;
      if ((at.dx - card.x).abs() <= half && (at.dy - card.y).abs() <= half) {
        found = _slots[index].key;
        order = card.order;
      }
    }
    return found;
  }

  /// Draws the picture in [size] with [corners]. The cards keep clear of
  /// [head] at its top and of [foot] at its bottom, and words of [aside] at
  /// its top left corner.
  void paint(
    Canvas canvas,
    Size size, {
    required BorderRadius corners,
    double head = 0,
    double foot = 0,
    double aside = 0,
  }) {
    if (_toneTo == null || size.height < 6) return;
    final tones = _tones;
    final outline = corners.toRRect(Offset.zero & size);
    canvas
      ..save()
      ..clipRRect(outline)
      ..drawColor(tones.ground, BlendMode.src);
    final room = Size(size.width, math.max(1, size.height - head - foot));
    _size = room;
    _origin = Offset(0, head);
    canvas.translate(0, head);
    final stage = _Stage(this, canvas, room, tones, _toneTo!, aside);
    _settle(stage);
    final shown = _from == null ? 1.0 : smooth(segment(_since, .22, .6));
    stage.under(shown);
    final order = [for (var i = 0; i < _cards.length; i++) i]
      ..sort((a, b) {
        final by = _cards[a].order.compareTo(_cards[b].order);
        return by == 0 ? a.compareTo(b) : by;
      });
    for (final index in order) {
      _paintCard(canvas, _cards[index], tones);
    }
    stage.over(shown);
    canvas.restore();
    if (_since > 2.5) _from = null;
  }

  /// Puts every card where it is now: in its arrangement, or on the way.
  void _settle(_Stage stage) {
    final count = _slots.length;
    while (_cards.length < count) {
      _cards.add(_Card());
    }
    if (_cards.length > count) _cards = _cards.sublist(0, count);
    final from = _from;
    final to = _Card();
    for (var i = 0; i < count; i++) {
      final card = _cards[i];
      final held = card.face;
      to.clear();
      stage.arrange(i, to);
      if (from == null || i >= from.length) {
        card.copy(to);
        card.face ??= held;
        continue;
      }
      final start = from[i];
      final along = springAt(
        _since - .012 * (i * 5 % count),
        stiffness: 78,
        damping: .84,
      );
      final share = along.clamp(0.0, 1.0);
      if (share >= .9995) {
        card.copy(to);
        card.face ??= held;
        continue;
      }
      final arc = math.sin(math.pi * share);
      card
        ..copy(to)
        ..x = mix(start.x, to.x, along)
        ..y = mix(start.y, to.y, along) - arc * (18 + i * 37 % 34)
        ..size = math.max(4, mix(start.size, to.size, along))
        ..angle = mix(start.angle, to.angle, along) + arc * (i % 3 - 1) * .16
        ..alpha = mix(start.alpha, to.alpha, math.min(1, share * 1.3))
        ..lift = math.max(to.lift, arc * .8)
        ..order = to.order + (1 - share) * .5;
      if (to.face == null) {
        card
          ..face = start.face
          ..fill = start.fill;
      } else if (start.face != null && start.face != to.face) {
        card
          ..back = start.face
          ..backFill = start.fill
          ..turned = share * 1.15;
      }
    }
  }

  static double _corner(_Face face, double size) =>
      face.kind == _FaceKind.icon || face.kind == _FaceKind.blank
      ? size * .27
      : (size * .15).clamp(7.0, 26.0);

  void _paintCard(Canvas canvas, _Card card, ShelfTones tones) {
    var face = card.face;
    if (face == null || card.alpha < .01 || card.size < 2) return;
    var fill = card.fill;
    var width = 1.0;
    final back = card.back;
    if (back != null && card.turned < 1) {
      final turn = smooth(card.turned);
      width = math.max(.02, math.cos(turn * math.pi).abs());
      if (turn < .5) {
        face = back;
        fill = card.backFill ?? fill;
      }
    }
    final half = card.size / 2;
    final box = Rect.fromLTRB(-half, -half, half, half);
    final shape = RRect.fromRectAndRadius(
      box,
      Radius.circular(_corner(face, card.size)),
    );
    canvas
      ..save()
      ..translate(card.x, card.y);
    if (card.angle != 0) canvas.rotate(card.angle);
    if (width < 1) canvas.scale(width, 1);
    if (card.lift > .02) {
      canvas.drawRRect(
        shape.deflate(1).shift(Offset(0, card.size * .07)),
        Paint()
          ..color = Colors.black.withValues(
            alpha: .34 * card.lift.clamp(0.0, 1.0) * card.alpha,
          )
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, card.size * .11),
      );
    }
    final alpha = card.alpha.clamp(0.0, 1.0);
    if (face.kind == _FaceKind.blank || face.kind == _FaceKind.note) {
      canvas.drawRRect(shape, Paint()..color = _faded(tones.blank, alpha));
      if (face.kind == _FaceKind.note) {
        _type.paintGlyph(
          canvas,
          Icons.music_note,
          card.size * .4,
          _stepped(tones.ink, .45 * alpha),
        );
      }
    } else {
      if (fill < 1) _paintFace(canvas, face, shape, alpha, _sleepIn(tones));
      if (fill > 0) {
        if (fill < 1) {
          canvas
            ..save()
            ..clipPath(_surface(card.size, fill));
        }
        _paintFace(canvas, face, shape, alpha, null);
        if (fill < 1) canvas.restore();
      }
    }
    canvas.restore();
  }

  _Sleep _sleepIn(ShelfTones tones) {
    if (_sleepOf != tones) {
      _sleepOf = tones;
      _sleep = _Sleep(tones);
    }
    return _sleep!;
  }

  /// The part of a card below the wave its colour rises in.
  Path _surface(double size, double fill) {
    final half = size / 2;
    final line = half - size * mix(-.06, 1.06, fill);
    final path = Path()..moveTo(-half, half);
    for (var i = 0; i <= 14; i++) {
      final at = i / 14;
      path.lineTo(
        -half + size * at,
        line + math.sin(at * math.pi * 2.6 + _clock * 4.6) * size * .03,
      );
    }
    return path
      ..lineTo(half, half)
      ..close();
  }

  void _paintFace(
    Canvas canvas,
    _Face face,
    RRect shape,
    double alpha,
    _Sleep? sleep,
  ) {
    if (face.kind == _FaceKind.cover) {
      final shader = covers.shader;
      if (shader == null) {
        canvas.drawRRect(shape, Paint()..color = _faded(_toneTo!.blank, alpha));
        return;
      }
      _paintCrop(
        canvas,
        shader,
        covers.cell(face.index),
        shape,
        alpha: alpha,
        filter: sleep?.filter,
      );
      return;
    }
    final icon = icons[face.key!];
    if (icon == null) return;
    paintShelfIcon(
      canvas,
      icon,
      shape,
      _type,
      alpha: alpha,
      sleep: sleep?.of,
      filter: sleep?.filter,
    );
  }
}

Color _faded(Color color, double alpha) =>
    alpha >= 1 ? color : color.withValues(alpha: color.a * alpha);

/// Words that fade do so in steps, each of which is laid out once.
Color _stepped(Color color, double alpha) =>
    color.withValues(alpha: (alpha.clamp(0.0, 1.0) * 20).round() / 20);

/// Fills [shape], around the origin, with the [source] part of an image.
void _paintCrop(
  Canvas canvas,
  Shader shader,
  Rect source,
  RRect shape, {
  double alpha = 1,
  ColorFilter? filter,
}) {
  final scale = shape.width / source.width;
  final paint = Paint()
    ..color = Colors.black.withValues(alpha: alpha)
    ..shader = shader;
  if (filter != null) paint.colorFilter = filter;
  canvas
    ..save()
    ..scale(scale)
    ..translate(-source.center.dx, -source.center.dy)
    ..drawRRect(
      RRect.fromRectAndRadius(source, Radius.circular(shape.tlRadiusX / scale)),
      paint,
    )
    ..restore();
}

/// Draws [icon] in [shape], which stands around the origin. While it sleeps
/// its flat colours go through [sleep] and its picture through [filter].
void paintShelfIcon(
  Canvas canvas,
  ShelfIcon icon,
  RRect shape,
  PictureType type, {
  double alpha = 1,
  Color Function(Color color)? sleep,
  ColorFilter? filter,
}) {
  Color tone(Color color) => sleep == null ? color : sleep(color);
  if (icon.hasPicture) {
    if (icon.plate case final plate?) {
      canvas.drawRRect(shape, Paint()..color = _faded(tone(plate), alpha));
    }
    _paintCrop(
      canvas,
      icon.shader,
      icon.crop,
      shape,
      alpha: alpha,
      filter: filter,
    );
    return;
  }
  final (ground, ink) = icon.letter.colors;
  canvas.drawRRect(shape, Paint()..color = _faded(tone(ground), alpha));
  final size = shape.height * ShelfLetter.size;
  type.paint(
    canvas,
    icon.letter.letter,
    0,
    size * ShelfLetter.capHeight / 2,
    size,
    800,
    alpha >= 1 ? tone(ink) : _stepped(tone(ink), alpha),
    centered: true,
  );
}
