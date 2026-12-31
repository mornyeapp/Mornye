import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/utils/look_curve.dart';
import 'package:mornye/utils/look_layout.dart';

/// What a finger holds of a part.
enum LookGrip { move, size, wide }

/// How a timeline, the buttons or the volume bar stand.
enum LookShape { row, standing, large }

/// Changes one player: every change can be undone, and a drag on a part moves
/// it, makes it larger or turns it. All places are on the page of [form].
class PlayerLookEditor extends ChangeNotifier {
  PlayerLookEditor({
    required PlayerLook look,
    required this.form,
    required this.keep,
    this.onCrowded,
    math.Random? random,
  }) : _look = look,
       _random = random ?? math.Random();

  final LookForm form;

  /// Saves a changed player and hands it back: a ready one comes back as a
  /// copy of it.
  final PlayerLook Function(PlayerLook look) keep;

  /// A part was added that covers others however small it gets.
  final VoidCallback? onCrowded;
  final math.Random _random;

  PlayerLook _look;
  PlayerLook get look => _look;

  /// A slot, a sticker's id or [background]; null for the whole player.
  String? get selected => _selected;
  String? _selected;
  static const background = 'bg';

  final _before = <PlayerLook>[];
  bool get canUndo => _before.isNotEmpty;
  static const _steps = 60;

  /// Where everything stands now, with full heights, and what lies over what.
  Map<String, LookItem> items = const {};

  /// The text size [items] stand in, see [layOutLook].
  double letters = 1;

  /// The way of a timeline around the cover, as it is drawn.
  LookCurve? curve;

  /// The lines a dragged part has snapped to, as (vertical, place).
  List<(bool, double)> guides = const [];

  double get _w => form.width;
  double get _h => form.height;
  bool get _phone => form == LookForm.phone;
  LookPage get page => _look.page(form);
  Map<String, LookItem> get _places => lookStartOf(_look, form);

  // Changes

  void _commit(PlayerLook before) {
    if (before == _look) return;
    _look = keep(_look);
    _before.add(before.ready ? before.copyWith(id: _look.id) : before);
    if (_before.length > _steps) _before.removeAt(0);
  }

  void change(PlayerLook Function(PlayerLook look) to) {
    letGo();
    final before = _look;
    _look = to(_look);
    _commit(before);
    notifyListeners();
  }

  void changePage(LookPage Function(LookPage page) to) =>
      change((look) => look.withPage(form, to(look.page(form))));

  PlayerLook? _runFrom;
  Timer? _runEnd;

  /// One of many small changes that are undone as one: a slider's or a
  /// wheel's. The run ends a moment after the last of them.
  void run(PlayerLook Function(PlayerLook look) to) {
    letGo();
    _runFrom ??= _look;
    _look = to(_look);
    _runEnd?.cancel();
    _runEnd = Timer(const Duration(milliseconds: 350), endRun);
    notifyListeners();
  }

  /// Whether no finger, slider or wheel is changing the player right now.
  bool get resting => _held == null && _runFrom == null;

  void endRun() {
    _runEnd?.cancel();
    final before = _runFrom;
    _runFrom = null;
    if (before == null) return;
    _commit(before);
    notifyListeners();
  }

  @override
  void dispose() {
    _runEnd?.cancel();
    super.dispose();
  }

  void undo() {
    if (_held != null) return cancelHold();
    endRun();
    if (_before.isEmpty) return;
    final last = _before.removeLast();
    // What a ready player was is kept in the copy made from it.
    _look = keep(
      last.copyWith(id: _look.id, base: _look.base, number: _look.number),
    );
    if (isSticker(_selected) && _sticker(_selected!) == null) _selected = null;
    if (_selected == background && _look.background == null) _selected = null;
    notifyListeners();
  }

  void select(String? name) {
    if (name == _selected) return;
    cancelHold();
    _selected = name;
    notifyListeners();
  }

  // Parts

  bool isSticker(String? name) =>
      name != null && name != background && !LookSlot.all.contains(name);

  LookSticker? _sticker(String id) {
    for (final sticker in page.stickers) {
      if (sticker.id == id) return sticker;
    }
    return null;
  }

  LookSticker? get sticker =>
      isSticker(_selected) ? _sticker(_selected!) : null;

  /// Whether the timeline runs around the cover.
  bool get curved => lookCurves(_look, page);

  /// Whether a part has a middle and a turn instead of a box.
  bool turns(String name) =>
      name == LookSlot.cover ||
      isSticker(name) ||
      name == LookSlot.line && curved;

  /// Whether the layout decides where [name] stands.
  bool isFixed(String? name) =>
      name != null &&
      name != background &&
      !isSticker(name) &&
      (_look.layout == LookLayout.panel || _look.layout == LookLayout.queue);

  LookItem? itemOf(String name) => isSticker(name)
      ? _sticker(name)?.at
      : _look.layout == LookLayout.free
      ? _itemIn(_look, name)
      : items[name];

  /// The player with its parts free to move, each where it stood.
  PlayerLook _apart(PlayerLook look) {
    final page = look.page(form);
    if (look.layout == LookLayout.free && page.items.isNotEmpty) return look;
    final fixed = look.layout != LookLayout.free;
    // A line around the cover follows it, wherever that stands.
    final around = lookCurves(look, page);
    return look
        .copyWith(layout: LookLayout.free)
        .withPage(
          form,
          page.copyWith(
            ring: fixed ? () => null : null,
            items: {
              ..._places,
              if (fixed)
                for (final slot in LookSlot.all)
                  if (!around || slot != LookSlot.line)
                    if (items[slot] case final item?)
                      slot: switch (slot) {
                        LookSlot.cover => item.copyWith(h: 0),
                        LookSlot.next => lookPlainRows(item, letters),
                        _ => item,
                      },
            },
            order: lookOrder(page),
          ),
        );
  }

  PlayerLook _placed(PlayerLook look, String name, LookItem item) {
    final page = look.page(form);
    if (isSticker(name)) {
      return look.withPage(
        form,
        page.copyWith(
          stickers: [
            for (final sticker in page.stickers)
              sticker.id == name ? sticker.copyWith(at: item) : sticker,
          ],
        ),
      );
    }
    if (name == LookSlot.line && lookCurves(look, page)) {
      final ring = lookRingOwn(look, look.art, _coverIn(page), item);
      return look.withPage(form, page.copyWith(ring: () => ring));
    }
    return look.withPage(
      form,
      page.copyWith(items: {...page.items, name: item}),
    );
  }

  LookItem _coverIn(LookPage page) =>
      page.items[LookSlot.cover] ?? _places[LookSlot.cover]!;

  LookItem _ringIn(PlayerLook look) {
    final page = look.page(form);
    return lookRing(
      look,
      look.art,
      _coverIn(page),
      own: page.ring,
      page: Size(_w, _h),
    );
  }

  /// Changes the place of the chosen part, once its layout lets it move.
  bool place(LookItem Function(LookItem item) to) {
    final name = _selected;
    if (name == null || name == background || isFixed(name)) return false;
    change((look) {
      final apart = isSticker(name) ? look : _apart(look);
      final item = _itemIn(apart, name);
      return item == null ? apart : _placed(apart, name, to(item));
    });
    return true;
  }

  LookItem? _itemIn(PlayerLook look, String name) {
    final page = look.page(form);
    if (name == LookSlot.line && lookCurves(look, page)) return _ringIn(look);
    if (!isSticker(name)) return page.items[name] ?? _places[name];
    for (final sticker in page.stickers) {
      if (sticker.id == name) return sticker.at;
    }
    return null;
  }

  void nudge(double dx, double dy) =>
      place((item) => item.copyWith(cx: item.cx + dx, cy: item.cy + dy));

  // What lies where

  /// The uppermost part at [at], or null.
  String? partAt(Offset at, {Map<String, LookItem> travelling = const {}}) {
    final order = lookOrder(page);
    final names = _look.layout == LookLayout.free
        ? order.reversed
        : [
            for (final sticker in page.stickers.reversed)
              if (sticker.front) sticker.id,
            ...LookSlot.flat,
            LookSlot.cover,
            for (final sticker in page.stickers.reversed)
              if (!sticker.front) sticker.id,
          ];
    for (final name in names) {
      if (_hits(name, travelling[name] ?? items[name], at, 0)) return name;
    }
    return null;
  }

  bool isOver(String name, Offset at, [double room = 0]) =>
      _hits(name, items[name], at, room);

  bool _hits(String name, LookItem? item, Offset at, double room) {
    if (item == null) return false;
    final away = at - Offset(item.cx, item.cy);
    if (name == LookSlot.cover && _look.art.round) {
      return away.distance < item.w / 2 + room;
    }
    if (name == LookSlot.clock && _look.clock?.face == LookFace.hands) {
      // The cover shows inside the marks, and is held there.
      return away.distance < item.w / 2 * (_dialBare ? 1 : .4) + room;
    }
    final cos = math.cos(-item.turn);
    final sin = math.sin(-item.turn);
    final x = away.dx * cos - away.dy * sin;
    final y = away.dx * sin + away.dy * cos;
    if (name == LookSlot.line) {
      if (curve case final curve?) {
        return curve.nearest(Offset(x, y)).$1 < 22 + room;
      }
    }
    return x.abs() < math.max(item.w / 2, 12) + room &&
        y.abs() < math.max(item.h / 2, 12) + room;
  }

  /// Whether no cover lies under the hands of the clock.
  bool get _dialBare {
    final clock = items[LookSlot.clock];
    final cover = items[LookSlot.cover];
    if (clock == null || cover == null) return true;
    return Offset(clock.cx - cover.cx, clock.cy - cover.cy).distance >
        cover.w / 2;
  }

  // Dragging

  String? get held => _held;
  String? _held;
  LookGrip _grip = LookGrip.move;
  LookGrip get grip => _grip;
  Offset _from = Offset.zero;
  LookItem _start = const LookItem(cx: 0, cy: 0, w: 1);
  LookBackground? _startBackground;
  PlayerLook? _startLook;
  PlayerLook? _initialLayout;

  /// Takes hold of [name] at [at]. False where its layout keeps it in place.
  bool begin(String name, LookGrip grip, Offset at, {LookItem? visible}) {
    if (_held != null) return false;
    if (isFixed(name)) {
      select(name);
      return false;
    }
    endRun();
    final before = _look;
    if (name == background) {
      _startBackground = _look.background;
      if (_startBackground == null) return false;
    } else {
      final apart = isSticker(name) ? _look : _apart(_look);
      final item = _itemIn(apart, name);
      if (item == null) return false;
      _look = apart;
      final caught = visible == null
          ? item
          : switch (name) {
              LookSlot.next => lookPlainRows(visible, letters),
              _ when item.h == 0 => visible.copyWith(h: 0),
              _ => visible.copyWith(align: visible.align.clamp(0, 1)),
            };
      _start = switch (name) {
        LookSlot.clock => visible ?? items[name] ?? item,
        LookSlot.date => _trimmed(caught),
        _ => caught,
      };
    }
    _startLook = before;
    _initialLayout = _look;
    _held = name;
    _grip = grip;
    _from = at;
    _selected = name;
    notifyListeners();
    return true;
  }

  static const _least = {
    LookSlot.title: Size(120, 30),
    LookSlot.buttons: Size(60, 56),
    LookSlot.parts: Size(48, 48),
    LookSlot.volume: Size(44, 44),
    LookSlot.lyric: Size(140, 36),
    LookSlot.next: Size(200, 60),
    LookSlot.line: Size(44, 44),
    LookSlot.clock: Size(70, 40),
    LookSlot.date: Size(60, 17),
  };

  /// The day in no more room than its words may take, so it can go to every
  /// place on the page.
  LookItem _trimmed(LookItem item) {
    final w = math.min(
      item.w,
      item.size *
          switch (_look.clock?.date) {
            LookDate.sheet => LookClock.sheetWide,
            LookDate.short => 5,
            _ => 12.5,
          },
    );
    return item.copyWith(cx: item.cx + (item.w - w) * (item.align - .5), w: w);
  }

  /// Follows the finger to [at]. [near] is how close a part snaps; [spare]
  /// is how far the picture behind the player can move, in both ways.
  void pull(Offset at, {double near = 7, Size spare = Size.zero}) {
    final name = _held;
    if (name == null) return;
    final previousGuides = guides;
    guides = const [];
    final d = at - _from;
    if (name == background) {
      final start = _startBackground!;
      final next = _look.background!.copyWith(
        dx: spare.width > 2
            ? (start.dx + d.dx * 2 / spare.width).clamp(-1, 1)
            : 0,
        dy: spare.height > 2
            ? (start.dy + d.dy * 2 / spare.height).clamp(-1, 1)
            : 0,
      );
      if (next == _look.background) return;
      _look = _look.copyWith(background: () => next);
    } else {
      final item = switch (_grip) {
        LookGrip.move when turns(name) => _moveSpot(name, d, near),
        LookGrip.move => _moveBox(name, d, near),
        _ when turns(name) => _turnSpot(at),
        _ when name == LookSlot.title => _sizeTitle(d, near),
        _ when name == LookSlot.clock => _sizeClock(d, near),
        _ when name == LookSlot.date => _sizeDate(d),
        _ when name == LookSlot.lock => _start,
        _ => _sizeBox(name, d, near),
      };
      if (item == _itemIn(_look, name)) {
        if (!listEquals(previousGuides, guides)) notifyListeners();
        return;
      }
      _look = _placed(_look, name, item);
    }
    notifyListeners();
  }

  void letGo() => _finishHold(save: true);

  /// Give up the entire gesture, including any change to a free layout.
  void cancelHold() => _finishHold(save: false);

  void _finishHold({required bool save}) {
    final before = _startLook;
    if (before == null) return;
    _held = null;
    _startLook = null;
    _startBackground = null;
    guides = const [];
    // Freeing a ready layout alone is not an edit. A pinch over text,
    // or a drag back to the starting point, can end with no change.
    if (save && _look != _initialLayout) {
      _commit(before);
    } else {
      _look = before;
    }
    _initialLayout = null;
    notifyListeners();
  }

  /// Scale and rotation restart when the pointer count changes. Keep the
  /// position already reached and the original undo point.
  void restartPinch() {
    final name = _held;
    if (name == null) return;
    if (name == background) {
      _startBackground = _look.background;
    } else if (turns(name)) {
      _start = _itemIn(_look, name)!;
    }
    if (guides.isNotEmpty) {
      guides = const [];
      notifyListeners();
    }
  }

  /// Two fingers: [scale] and [turn] since they came down.
  void pinch(double scale, double turn) {
    final name = _held;
    if (name == background) {
      final zoom = (_startBackground!.zoom * scale).clamp(
        1.0,
        LookBackground.maxZoom,
      );
      if (zoom == _look.background!.zoom) return;
      _look = _look.copyWith(
        background: () => _look.background!.copyWith(zoom: zoom),
      );
      notifyListeners();
      return;
    }
    if (name == null || !turns(name)) return;
    final item = _start.copyWith(
      w: _wide(_start.w * scale),
      turn: _straight(_start.turn + turn),
    );
    if (item == _itemIn(_look, name)) return;
    _look = _placed(_look, name, item);
    notifyListeners();
  }

  /// One notch of a wheel over [name]: its size, or the picture's.
  void zoom(String name, double factor) {
    _selected = name;
    if (name == background) {
      if (_look.background == null) return;
      run(
        (look) => look.copyWith(
          background: () => look.background!.copyWith(
            zoom: (look.background!.zoom * factor).clamp(
              1,
              LookBackground.maxZoom,
            ),
          ),
        ),
      );
      return;
    }
    final letters = name == LookSlot.title || name == LookSlot.date;
    if (isFixed(name) || !letters && name != LookSlot.clock && !turns(name)) {
      notifyListeners();
      return;
    }
    run((look) {
      final apart = isSticker(name) ? look : _apart(look);
      final item = _itemIn(apart, name)!;
      return _placed(
        apart,
        name,
        name == LookSlot.clock
            ? _zoomClock(items[name] ?? item, factor)
            : letters
            ? item.copyWith(size: _letters(item.size * factor, name))
            : item.copyWith(w: _wide(item.w * factor)),
      );
    });
  }

  LookItem _zoomClock(LookItem item, double factor) {
    final w = (item.w * factor).clamp(80.0, _w - 16);
    final h = item.h * w / item.w;
    if (h > _bottom - _top) return item;
    return item.copyWith(
      cx: item.cx.clamp(8 + w / 2, _w - 8 - w / 2),
      cy: item.cy.clamp(_top + h / 2, _bottom - h / 2),
      w: w,
      h: h,
    );
  }

  double _wide(double w) =>
      w.clamp(_selected == LookSlot.line ? 120 : 44, _w * 2.6);
  double _letters(double size, [String slot = LookSlot.title]) =>
      slot == LookSlot.date
      ? size.clamp(13, _phone ? 80 : 150)
      : size.clamp(16, _phone ? 110 : 220);

  /// A turn close to a straight one becomes it.
  static double _straight(double turn) {
    const quarter = math.pi / 2;
    final whole = (turn / quarter).round() * quarter;
    final near = (turn - whole).abs() < 4 * math.pi / 180 ? whole : turn;
    return near.abs() > math.pi
        ? near - (near / (math.pi * 2)).round() * math.pi * 2
        : near;
  }

  double _guide(bool vertical, List<double> own, String name, double near) {
    final size = vertical ? _w : _h;
    final edge = _phone ? 24.0 : 48.0;
    final lines = [
      size / 2,
      if (vertical) ...[edge, size - edge],
    ];
    for (final MapEntry(:key, :value) in items.entries) {
      if (key == name || isSticker(key)) continue;
      final middle = vertical ? value.cx : value.cy;
      final half = key == LookSlot.cover || key == LookSlot.line && curved
          ? 0
          : (vertical ? value.w : value.h) / 2;
      lines.addAll(
        half == 0 ? [middle] : [middle - half, middle, middle + half],
      );
    }
    (double, double)? best;
    for (final at in own) {
      for (final line in lines) {
        final away = line - at;
        if (away.abs() < near && (best == null || away.abs() < best.$1.abs())) {
          best = (away, line);
        }
      }
    }
    if (best == null) return 0;
    guides = [...guides, (vertical, best.$2)];
    return best.$1;
  }

  LookItem _moveSpot(String name, Offset d, double near) {
    var cx = (_start.cx + d.dx).clamp(-_w * .15, _w * 1.15);
    var cy = (_start.cy + d.dy).clamp(-_h * .15, _h * 1.15);
    final level = _start.turn.abs() < .01;
    final halfW = _start.w / 2;
    final halfH = (items[name]?.h ?? _start.w) / 2;
    cx += _guide(
      true,
      [
        cx,
        if (level) ...[cx - halfW, cx + halfW],
      ],
      name,
      near,
    );
    cy += _guide(
      false,
      [
        cy,
        if (level) ...[cy - halfH, cy + halfH],
      ],
      name,
      near,
    );
    return _start.copyWith(cx: cx, cy: cy);
  }

  LookItem _turnSpot(Offset at) {
    final middle = Offset(_start.cx, _start.cy);
    final before = _from - middle;
    final now = at - middle;
    return _start.copyWith(
      w: _wide(_start.w * now.distance / math.max(12, before.distance)),
      turn: _straight(_start.turn + now.direction - before.direction),
    );
  }

  double get _top => 40;
  double get _bottom => _h - 22;

  LookItem _at(LookItem item, double x, double y) =>
      item.copyWith(cx: x + item.w / 2, cy: y + item.h / 2);

  LookItem _moveBox(String name, Offset d, double near) {
    final Size(:width, :height) = Size(_start.w, _start.h);
    double inX(double x) => x.clamp(8, math.max(8, _w - 8 - width));
    double inY(double y) => y.clamp(_top, math.max(_top, _bottom - height));
    var x = inX(_start.left + d.dx);
    var y = inY(_start.top + d.dy);
    x += _guide(true, [x, x + width / 2, x + width], name, near);
    y += _guide(false, [y, y + height / 2, y + height], name, near);
    return _at(_start, inX(x), inY(y));
  }

  LookItem _sizeTitle(Offset d, double near) {
    final x = _start.left;
    final most = _w - 8 - x;
    final least = _least[LookSlot.title]!.width;
    final top = _start.top;
    LookItem sized(double width, double size) => _start.copyWith(
      cx: x + width / 2,
      cy: top + _start.h / 2,
      w: width,
      size: size,
    );
    if (_grip == LookGrip.wide) {
      var width = (_start.w + d.dx).clamp(least, most);
      width += _guide(true, [x + width], LookSlot.title, near);
      return sized(width, _start.size);
    }
    final factor = math.max(
      .3,
      1 + (d.dx / _start.w + d.dy / math.max(60, _start.h)) / 2,
    );
    return sized(
      (_start.w * factor).clamp(least, most),
      _letters(_start.size * factor),
    );
  }

  LookItem _boxed(LookItem from, double x, double y, Size size) =>
      from.copyWith(
        cx: x + size.width / 2,
        cy: y + size.height / 2,
        w: size.width,
        h: size.height,
      );

  LookItem _sizeClock(Offset d, double near) {
    final clock = _look.clock!;
    final least = _least[LookSlot.clock]!;
    final x = _start.left;
    final y = _start.top;
    final most = Size(_w - 8 - x, _bottom - y);
    var w = (_start.w + d.dx).clamp(least.width, most.width);
    var h = (_start.h + d.dy).clamp(least.height, most.height);
    if (clock.face == LookFace.hands) {
      final side = math.min(math.max(w, h), most.shortestSide);
      return _boxed(_start, x, y, Size.square(math.max(90, side)));
    }
    w += _guide(true, [x + w], LookSlot.clock, near);
    if (clock.face == LookFace.tall) {
      h += _guide(false, [y + h], LookSlot.clock, near);
    }
    return _boxed(_start, x, y, lookClockSize(clock, Size(w, h)));
  }

  LookItem _sizeDate(Offset d) {
    final sheet = _look.clock?.date == LookDate.sheet;
    final wide = _start.size * LookClock.sheetWide;
    final factor = sheet
        ? 1 + (d.dx / wide + d.dy / (wide * LookClock.sheetTall)) / 2
        : 1 + d.dx / math.max(80, _start.w);
    final size = _letters(_start.size * math.max(.3, factor), LookSlot.date);
    final x = _start.left;
    final w = (_start.w * size / _start.size).clamp(60.0, _w - 8 - x);
    final h = _look.clock!.dateHeight(size);
    return _boxed(_start, x, _start.top, Size(w, h)).copyWith(size: size);
  }

  LookItem _sizeBox(String name, Offset d, double near) {
    final least = _least[name]!;
    final x = _start.left;
    final y = _start.top;
    var w = (_start.w + d.dx).clamp(least.width, _w - 8 - x);
    var h = (_start.h + d.dy).clamp(least.height, _bottom - y);
    w += _guide(true, [x + w], name, near);
    h += _guide(false, [y + h], name, near);
    final up = h > w;
    switch (name) {
      case LookSlot.line when up:
        w = w < 62 ? 44 : w.clamp(76, 140);
        h = math.max(180, h);
      case LookSlot.line:
        w = math.max(140, w);
        h = h < 66 ? 44 : h.clamp(76, 160);
      case LookSlot.volume when up:
        w = 44;
        h = math.max(140, h);
      case LookSlot.volume:
        w = math.max(140, w);
        h = 44;
      case LookSlot.parts when up:
        w = w.clamp(48, 76);
        h = math.max(120, h);
      case LookSlot.parts:
        w = math.max(120, w);
        h = h.clamp(48, 76);
      case LookSlot.buttons when up:
        h = math.max(200, h);
      case LookSlot.buttons:
        w = math.max(180, w);
      case LookSlot.next:
        h = math.max(1, ((h + 3) / 63).round()) * 63 - 3;
    }
    return _start.copyWith(cx: x + w / 2, cy: y + h / 2, w: w, h: h);
  }

  // Shapes and places

  static LookShape shapeOf(LookItem item) => item.standing
      ? LookShape.standing
      : item.h > 110 || item.h > 62 && item.h < 80
      ? LookShape.large
      : LookShape.row;

  Size _sizeOf(String slot, LookShape shape) {
    final wide = _phone ? 364.0 : 568.0;
    return switch ((slot, shape)) {
      (LookSlot.buttons, LookShape.row) => Size(wide, _phone ? 88 : 92),
      (LookSlot.buttons, LookShape.standing) =>
        _phone ? const Size(84, 372) : const Size(112, 420),
      (LookSlot.buttons, LookShape.large) => Size(wide, _phone ? 300 : 380),
      (LookSlot.line, LookShape.standing) => Size(44, _phone ? 420 : 460),
      (LookSlot.line, LookShape.large) =>
        _phone ? const Size(388, 76) : const Size(616, 104),
      (LookSlot.volume, LookShape.standing) => Size(44, _phone ? 260 : 300),
      _ => Size(wide, 44),
    };
  }

  /// Sends the timeline another way: straight or around the cover, which
  /// makes room for it.
  void setPath(LookPath path) {
    change((look) {
      look = _with(look, LookPart.timeline);
      if (path != LookPath.line) look = _with(look, LookPart.cover);
      if (path == look.path) return look;
      final to = look.copyWith(path: path);
      if (look.layout != LookLayout.free) return to;
      final page = look.page(form);
      // Placed anew: what was moved belongs to the other way.
      final fresh = to.withPage(form, page.copyWith(ring: () => null));
      return lookCurves(to, page)
          ? _fitted(fresh)
          : _settled(fresh, LookSlot.line);
    });
  }

  /// A cover that is all on the page stays so with a line around it.
  PlayerLook _fitted(PlayerLook look) {
    final cover = _coverIn(look.page(form));
    final area = Rect.fromLTRB(
      6,
      LookStage.headerOf(form, lock: look.isLock) - 6,
      _w - 6,
      _h - 6,
    );
    final tall = cover.w * look.art.tall;
    final own = Rect.fromCenter(
      center: Offset(cover.cx, cover.cy),
      width: cover.w,
      height: tall,
    );
    if (area.expandToInclude(own) != area) return look;
    final ring = _ringIn(look);
    final around = lookCurve(
      look,
      look.art,
      ring,
    ).room.shift(Offset(ring.cx, ring.cy));
    if (area.expandToInclude(around) == area) return look;
    // It keeps its middle where that leaves enough of it.
    final room = Rect.fromLTRB(
      math.max(area.left, own.left - 26),
      math.max(area.top, own.top - 26),
      math.min(area.right, own.right + 26),
      math.min(area.bottom, own.bottom + 26),
    );
    final fit = lookFitRing(look, look.art, room);
    return _placed(look, LookSlot.cover, fit.cover.copyWith(turn: cover.turn));
  }

  /// Stands a timeline, the buttons or the volume bar up, or lays it down.
  void shape(String slot, LookShape shape) {
    if (isFixed(slot)) return;
    change((look) {
      final apart = _apart(look);
      final item = _itemIn(apart, slot)!;
      final margin = _phone ? 14.0 : 40.0;
      final size = _sizeOf(slot, shape);
      final x = (item.cx - size.width / 2).clamp(
        margin,
        _w - margin - size.width,
      );
      final y = (item.cy - size.height / 2).clamp(96.0, _h - 30 - size.height);
      return _settled(
        _placed(
          apart,
          slot,
          item.copyWith(
            cx: x + size.width / 2,
            cy: y + size.height / 2,
            w: size.width,
            h: size.height,
          ),
        ),
        slot,
      );
    });
    select(slot);
  }

  /// The toolbar's Turn: a cover or a picture by 15 degrees, a part on its
  /// side.
  void turn() {
    final name = _selected;
    if (name == null || name == background || isFixed(name)) return;
    if (name == LookSlot.clock) {
      stand(switch (clockFlow) {
        LookFlow.row => LookFlow.two,
        LookFlow.two when _look.clock!.face != LookFace.tubes =>
          LookFlow.column,
        _ => LookFlow.row,
      });
      return;
    }
    if (turns(name)) {
      const step = math.pi / 12;
      place(
        (item) => item.copyWith(
          turn: _straight(((item.turn / step).round() + 1) * step),
        ),
      );
      return;
    }
    final item = itemOf(name);
    if (item == null) return;
    if (name != LookSlot.parts) {
      shape(name, item.standing ? LookShape.row : LookShape.standing);
      return;
    }
    change((look) {
      final apart = _apart(look);
      final item = _itemIn(apart, name)!;
      final room = math.min(
        1.0,
        math.min((_h - 130) / item.w, (_w - 28) / item.h),
      );
      final w = math.max(44.0, item.standing ? item.h * room : item.h);
      final h = math.max(44.0, item.standing ? item.w : item.w * room);
      final x = (item.cx - w / 2).clamp(14.0, math.max(14.0, _w - 14 - w));
      final y = (item.cy - h / 2).clamp(96.0, math.max(96.0, _h - 30 - h));
      return _settled(
        _grown(
          _placed(
            apart,
            name,
            item.copyWith(cx: x + w / 2, cy: y + h / 2, w: w, h: h),
          ),
        ),
        name,
      );
    });
  }

  /// Standing small buttons take the length they need.
  PlayerLook _grown(PlayerLook look) {
    final page = look.page(form);
    final item = page.items[LookSlot.parts];
    if (item == null || !item.standing) return look;
    final count = page.parts.where((part) => part.isButton).length;
    final h = (count * (item.w * 1.05 + 3) - 3).clamp(60.0, _h - 130);
    return _placed(
      look,
      LookSlot.parts,
      item.copyWith(cy: item.top + h / 2, h: h),
    );
  }

  /// A part that is added, stood up or laid down goes where it covers no
  /// other one, as near as there is room; a standing one goes to a side.
  PlayerLook _settled(PlayerLook look, String slot) {
    if (look.layout != LookLayout.free) return look;
    final page = look.page(form);
    final item = page.items[slot] ?? _places[slot]!;
    final margin = _phone ? 14.0 : 40.0;
    final up = item.standing;
    final around = lookCurves(look, page);
    final others = <(Rect, double)>[
      for (final other in LookSlot.flat)
        if (other != slot &&
            lookShows(look, page, other) &&
            (other != LookSlot.line || !around))
          if (page.items[other] ?? _places[other] case final at?)
            (
              Rect.fromLTWH(
                at.left,
                at.top - 12,
                at.w,
                at.h + (other == LookSlot.line ? 48 : 24),
              ),
              1,
            ),
    ];
    if (lookShows(look, page, LookSlot.cover)) {
      final cover = around ? _ringIn(look) : _coverIn(page);
      final share = around && look.path != LookPath.edge || look.art.round
          ? .76
          : .94;
      others.add((
        Rect.fromCenter(
          center: Offset(cover.cx, cover.cy),
          width: cover.w * share,
          height: (around ? cover.h : cover.w * look.art.tall) * share,
        ),
        .16,
      ));
    }
    final h = item.h + (slot == LookSlot.line ? 24 : 0);
    final across = up ? 6.0 : math.max(8.0, _w - 2 * margin - item.w);
    var least = double.infinity;
    var best = Offset(item.left, item.top);
    final first = !look.isLock
        ? 98.0
        : switch (slot) {
            LookSlot.clock => 48.0,
            LookSlot.lyric => 64.0,
            _ => 98.0,
          };
    final last = _h - (look.isLock ? 24 : 4) - h;
    for (var y = first; y <= last; y += 4) {
      for (var x = margin; x <= _w - margin - item.w + .1; x += across) {
        var cost = (Offset(x, y) - Offset(item.left, item.top)).distance * 5;
        if (up) {
          cost += math.min(x - margin, _w - margin - item.w - x) * 14;
          if (x < _w / 2) cost += 240;
        }
        for (final (rect, weight) in others) {
          final w =
              math.min(x + item.w, rect.right) - math.max(x, rect.left) + 8;
          final tall = math.min(y + h, rect.bottom) - math.max(y, rect.top) + 8;
          if (w > 0 && tall > 0) cost += w * tall * weight;
        }
        if (cost < least) {
          least = cost;
          best = Offset(x, y);
        }
      }
    }
    return _placed(look, slot, _at(item, best.dx, best.dy));
  }

  /// How much of [slot] lies over the other parts, from 0 to 1.
  double _overlap(PlayerLook look, String slot) {
    final page = look.page(form);
    final item = page.items[slot]!;
    final box = Rect.fromLTWH(item.left, item.top, item.w, item.h);
    final room = slot == LookSlot.clock ? 9.0 : 0.0;
    final around = lookCurves(look, page);
    var over = 0.0;
    for (final other in LookSlot.flat) {
      if (other == slot || !lookShows(look, page, other)) continue;
      if (other == LookSlot.line && around) continue;
      final at = page.items[other] ?? _places[other];
      if (at == null) continue;
      final shared = box.intersect(
        Rect.fromLTRB(
          at.left,
          at.top - room,
          at.left + at.w,
          at.top + at.h + room + (other == LookSlot.line ? 20 : 0),
        ),
      );
      if (shared.width > 0 && shared.height > 0) {
        over += shared.width * shared.height;
      }
    }
    return over / (box.width * box.height);
  }

  /// Finds room for a clock or the lyrics between the other parts, and makes
  /// them smaller where there is none.
  PlayerLook _tucked(PlayerLook look, String slot) {
    final clock = slot == LookSlot.clock;
    bool fits(PlayerLook look) => _overlap(look, slot) < (clock ? .002 : .012);
    if (fits(look)) return look;
    final item = look.page(form).items[slot]!;
    for (final share
        in clock
            ? const [1.0, .86, .72, .6, .5, .42]
            : const [1.0, .8, .6, .42, .2]) {
      if (clock && share < 1 && item.h * share < 60) break;
      final size = Size(
        clock ? item.w * share : item.w,
        math.max(item.h * share, 44),
      );
      final to = _settled(
        _placed(
          look,
          slot,
          _boxed(item, item.cx - size.width / 2, item.top, size),
        ),
        slot,
      );
      if (fits(to)) return to;
    }
    if (!clock) {
      if (_madeRoom(look, item) case final made?) return made;
    }
    onCrowded?.call();
    return _settled(
      clock
          ? look
          : _placed(
              look,
              slot,
              _boxed(
                item,
                item.left,
                item.top,
                Size(item.w, math.max(item.h * .4, 44)),
              ),
            ),
      slot,
    );
  }

  /// Lyrics under a clock that got smaller for them.
  PlayerLook? _madeRoom(PlayerLook look, LookItem lyrics) {
    final page = look.page(form);
    final clock = look.clock;
    if (clock == null || clock.face == LookFace.hands) return null;
    if (!lookShows(look, page, LookSlot.clock)) return null;
    final at = fitLookClock(clock, page.items[LookSlot.clock]!, _w);
    for (final share in const [.8, .62, .48, .36]) {
      if (at.h * share < 84) break;
      final small = _placed(
        look,
        LookSlot.clock,
        _boxed(
          at,
          at.left,
          at.top,
          lookClockSize(clock, Size(at.w, at.h * share)),
        ),
      );
      final top = small.page(form).items[LookSlot.clock]!;
      for (final part in const [1.0, .8, .6]) {
        final to = _placed(
          small,
          LookSlot.lyric,
          _boxed(
            lyrics,
            lyrics.left,
            top.top + top.h + 14,
            Size(lyrics.w, lyrics.h * part),
          ),
        );
        if (_overlap(to, LookSlot.lyric) < .012) return to;
      }
    }
    return null;
  }

  // The clock

  LookFlow get clockFlow {
    final item = items[LookSlot.clock] ?? _itemIn(_look, LookSlot.clock)!;
    return _look.clock!.face.flowIn(Size(item.w, item.h));
  }

  void setClock(LookClock Function(LookClock clock) to) => change((look) {
    look = _with(look, LookPart.clock);
    final clock = to(look.clock!);
    final next = look.copyWith(clock: clock);
    if (clock.face == look.clock!.face) return next;
    var fitted = next;
    for (final form in LookForm.values) {
      fitted = _clockIn(fitted, form);
    }
    return lookShows(fitted, fitted.page(form), LookSlot.clock)
        ? _tucked(fitted, LookSlot.clock)
        : fitted;
  });

  /// Another kind of clock keeps the place and the width of the last one. One
  /// with hands goes around a round cover.
  static PlayerLook _clockIn(PlayerLook look, LookForm form) {
    final page = look.page(form);
    final start = lookStartOf(look, form);
    final item = page.items[LookSlot.clock] ?? start[LookSlot.clock]!;
    final LookForm(:width, :height) = form;
    final hands = look.clock!.face == LookFace.hands;
    var cx = item.cx;
    var top = item.top;
    var size = Size(item.w, item.h);
    if (hands &&
        lookShows(look, page, LookSlot.cover) &&
        (look.art.round || look.art == LookArt.deck)) {
      final cover = page.items[LookSlot.cover] ?? start[LookSlot.cover]!;
      final side = math.min(cover.w * 1.16, math.min(width - 28, height - 60));
      size = Size.square(side);
      cx = cover.cx;
      top = cover.cy - side / 2;
    } else if (hands) {
      size = Size.square(
        math.min(size.longestSide, math.min(width - 28, height * .8)),
      );
    } else {
      size = lookClockSize(look.clock!, size);
    }
    final to = LookItem.box(
      (cx - size.width / 2).clamp(8, math.max(8, width - 8 - size.width)),
      top.clamp(8, math.max(8, height - 24 - size.height)),
      size.width,
      size.height,
    );
    return look.withPage(
      form,
      page.copyWith(items: {...page.items, LookSlot.clock: to}),
    );
  }

  /// Stands the clock's digits in one line, in two, or one under the other.
  void stand(LookFlow flow) {
    change((look) {
      final item = _itemIn(look, LookSlot.clock)!;
      final margin = _phone ? 14.0 : 40.0;
      final size = _clockSize(look.clock!.face, flow);
      final to = LookItem.box(
        (item.cx - size.width / 2).clamp(margin, _w - margin - size.width),
        item.top.clamp(60, _h - 30 - size.height),
        size.width,
        size.height,
      );
      return _tucked(_placed(look, LookSlot.clock, to), LookSlot.clock);
    });
    select(LookSlot.clock);
  }

  Size _clockSize(LookFace face, LookFlow flow) {
    final ratio = face.ratio(flow);
    double of(double phone, double tablet, double computer) => switch (form) {
      LookForm.phone => phone,
      LookForm.tablet => tablet,
      LookForm.computer => computer,
    };
    switch (flow) {
      case LookFlow.row:
        final w = of(364, 600, 720);
        return Size(w, w * (ratio ?? .55));
      case LookFlow.two:
        final share = ratio ?? 1.2;
        final h = math.min(of(364, 480, 540) * share, of(560, 620, 720));
        return Size(h / share, h);
      case LookFlow.column:
        final h = of(700, 680, 780);
        return Size(h / (ratio ?? 5), h);
    }
  }

  /// Shows the day another way. A calendar's sheet needs larger letters, and
  /// words get back to the size of the page's own.
  void setDate(LookDate date) => change((look) {
    look = _with(look, LookPart.date);
    final was = look.clock!.date;
    if (date == was) return look;
    var to = look.copyWith(clock: look.clock!.copyWith(date: date));
    if (date != LookDate.sheet && was != LookDate.sheet) return to;
    for (final form in LookForm.values) {
      final page = to.page(form);
      final phone = form == LookForm.phone;
      final item =
          page.items[LookSlot.date] ?? lookStartOf(to, form)[LookSlot.date]!;
      final size = date == LookDate.sheet
          ? math.max(item.size, phone ? 26.0 : 44.0)
          : phone
          ? 20.0
          : 28.0;
      final least =
          size * (date == LookDate.sheet ? LookClock.sheetWide : 12.5);
      final w = math.max(item.w, least);
      final h = to.clock!.dateHeight(size);
      to = to.withPage(
        form,
        page.copyWith(
          items: {
            ...page.items,
            LookSlot.date: item.copyWith(
              cx: item.left.clamp(8, math.max(8, form.width - 8 - w)) + w / 2,
              cy: item.top + h / 2,
              w: w,
              h: h,
              size: size,
            ),
          },
        ),
      );
    }
    return to;
  });

  // Adding and taking away

  /// The parts a layout has no room for.
  Set<LookPart> get missing => switch ((_look.layout, form)) {
    (LookLayout.panel || LookLayout.queue, LookForm.phone) => const {
      LookPart.upNext,
      LookPart.nextSong,
    },
    (LookLayout.panel, LookForm.tablet) ||
    (LookLayout.queue, _) => const {LookPart.nextSong},
    (LookLayout.large, LookForm.phone) => const {
      LookPart.upNext,
      LookPart.volume,
      LookPart.nextSong,
    },
    (LookLayout.large, LookForm.tablet) => const {
      LookPart.volume,
      LookPart.nextSong,
    },
    (LookLayout.side, LookForm.phone) => const {
      LookPart.volume,
      LookPart.quality,
    },
    (LookLayout.side, LookForm.tablet) => const {LookPart.volume},
    _ => const {},
  };

  static const _slots = {
    LookPart.volume: LookSlot.volume,
    LookPart.lyricLine: LookSlot.lyric,
    LookPart.nextSong: LookSlot.next,
  };

  /// The place of the other parts, for one that is added for the first time.
  static const _starts = {
    LookPart.cover: LookSlot.cover,
    LookPart.title: LookSlot.title,
    LookPart.timeline: LookSlot.line,
    LookPart.clock: LookSlot.clock,
    LookPart.date: LookSlot.date,
    LookPart.controls: LookSlot.buttons,
    LookPart.lock: LookSlot.lock,
  };

  /// On a page that began empty, a part whose first place was taken in the
  /// meantime looks for another.
  PlayerLook _welcomed(PlayerLook look, String slot) {
    if (!look.fromBlank || look.layout != LookLayout.free) return look;
    final page = look.page(form);
    final start = _places[slot]!;
    if ((page.items[slot] ?? start) != start) return look;
    if (slot == LookSlot.cover) return _coverBetween(look, start);
    if (slot == LookSlot.line && lookCurves(look, page)) return look;
    final placed = _placed(look, slot, start);
    final cover = _coverIn(page);
    final free =
        !lookShows(look, page, LookSlot.cover) ||
        !_boxOf(start).overlaps(
          Rect.fromCenter(
            center: Offset(cover.cx, cover.cy),
            width: cover.w,
            height: cover.w * look.art.tall,
          ),
        );
    return free && _overlap(placed, slot) < .02 ? look : _settled(placed, slot);
  }

  static Rect _boxOf(LookItem item) =>
      Rect.fromLTWH(item.left, item.top, item.w, item.h);

  /// The cover as large as it fits between the other parts, close to [start]:
  /// where it leaves the usual places free that are still empty, or else
  /// beside what is there. With no room for either it stays under them.
  PlayerLook _coverBetween(PlayerLook look, LookItem start) {
    final page = look.page(form);
    final usual = {
      LookSlot.parts,
      for (final MapEntry(:key, :value) in _starts.entries)
        if (key.isFor(form, lock: look.isLock)) value,
    };
    final first = look.isLock ? 48.0 : 90.0;
    for (final wait in const [true, false]) {
      final others = [
        for (final slot in LookSlot.flat)
          if (lookShows(look, page, slot) || wait && usual.contains(slot))
            if (page.items[slot] ?? _places[slot] case final at?)
              _boxOf(
                slot == LookSlot.line ? at.copyWith(h: at.h + 20) : at,
              ).inflate(10),
      ];
      for (final share in const [1.0, .9, .8, .7, .6, .5, .42]) {
        final w = start.w * share;
        final size = Size(w, w * look.art.tall);
        for (final cx in {start.cx, _w - start.cx}) {
          for (var step = 0; step * 4 <= _h; step++) {
            final cy = start.cy + (step.isOdd ? -8 : 8) * ((step + 1) ~/ 2);
            final box = Rect.fromCenter(
              center: Offset(cx, cy),
              width: size.width,
              height: size.height,
            );
            if (box.top < first || box.bottom > _h - 24) continue;
            if (others.any(box.overlaps)) continue;
            return _placed(
              look,
              LookSlot.cover,
              start.copyWith(cx: cx, cy: cy, w: w),
            );
          }
        }
      }
    }
    return look;
  }

  bool shows(LookPart part) => _has(_look, part);

  // The play buttons of a player are always there.
  bool _has(PlayerLook look, LookPart part) =>
      part == LookPart.controls && !look.isLock || look.has(form, part);

  /// Changes how [part] looks. One that is not on the page comes with it, so
  /// that every choice shows.
  void dress(LookPart part, PlayerLook Function(PlayerLook look) to) =>
      change((look) => to(_with(look, part)));

  PlayerLook _with(PlayerLook look, LookPart part) {
    if (_has(look, part)) return look;
    final page = look.page(form);
    var to = look.withPage(form, page.copyWith(parts: {...page.parts, part}));
    if (part.isButton) to = _grown(to);
    final slot = _slots[part];
    if (slot == null) {
      final first = part.isButton
          ? page.parts.any((part) => part.isButton)
                ? null
                : LookSlot.parts
          : _starts[part];
      return first == null ? to : _welcomed(to, first);
    }
    return look.isLock && slot == LookSlot.lyric
        ? _tucked(to, slot)
        : _settled(to, slot);
  }

  void toggle(LookPart part) {
    final adds = !page.parts.contains(part);
    change(
      (look) => adds
          ? _with(look, part)
          : look.withPage(
              form,
              page.copyWith(parts: {...page.parts}..remove(part)),
            ),
    );
    final slot = _slots[part];
    if (slot == null) return;
    select(adds && !isFixed(slot) ? slot : null);
  }

  /// The player as [layout] would show it.
  PlayerLook inLayout(LookLayout layout) => layout == LookLayout.free
      ? _apart(_look)
      : _whole(_look).copyWith(layout: layout);

  /// [look] with the parts that only free ones can be without.
  static PlayerLook _whole(PlayerLook look) {
    for (final form in LookForm.values) {
      final page = look.page(form);
      look = look.withPage(
        form,
        page.copyWith(
          parts: {
            LookPart.cover,
            LookPart.title,
            LookPart.timeline,
            ...page.parts,
          },
        ),
      );
    }
    return look;
  }

  void setLayout(LookLayout layout) {
    if (layout == _look.layout) return;
    change((look) => inLayout(layout));
  }

  void align(double align, [String slot = LookSlot.title]) {
    if (isFixed(slot)) return;
    change((look) {
      final apart = _apart(look);
      return _placed(apart, slot, _itemIn(apart, slot)!.copyWith(align: align));
    });
  }

  String _newId() {
    final taken = {for (final sticker in page.stickers) sticker.id};
    var i = 1;
    while (taken.contains('s$i')) {
      i++;
    }
    return 's$i';
  }

  void _add(LookSticker Function(String id, LookItem at) make) {
    final id = _newId();
    final n = page.stickers.length;
    changePage((page) {
      final at = LookItem(
        cx: _w / 2 + (n * 53) % 90 - 45,
        cy: _h * (_phone ? .36 : .42) + (n * 37) % 80 - 40,
        w: 100,
        turn: (n.isEven ? 5 : -5) * math.pi / 180,
      );
      return page.copyWith(
        stickers: [...page.stickers, make(id, at)],
        order: page.order.isEmpty ? null : [...page.order, id],
      );
    });
    select(id);
  }

  void addPicture(String picture, {required bool cutOut}) => _add(
    (id, at) => LookSticker(
      id: id,
      at: at.copyWith(w: _phone ? 156 : 250),
      style: cutOut ? StickerStyle.sticker : StickerStyle.print,
      picture: picture,
    ),
  );

  void addWords(String words) => _add(
    (id, at) => LookSticker(
      id: id,
      at: at.copyWith(
        w: math.min(_w * .8, (_phone ? 30 : 46) * (.62 * words.length + 1.5)),
      ),
      style: StickerStyle.label,
      words: words,
    ),
  );

  void _changeSticker(
    String id,
    LookSticker Function(LookSticker sticker) to,
  ) => changePage(
    (page) => page.copyWith(
      stickers: [
        for (final sticker in page.stickers)
          sticker.id == id ? to(sticker) : sticker,
      ],
    ),
  );

  /// Letters keep their height when the words or their style change.
  /// [tall] is a sticker's height for a width of 1.
  void changeWords(
    String id, {
    String? words,
    StickerStyle? style,
    required double Function(LookSticker sticker) tall,
  }) => _changeSticker(id, (sticker) {
    final to = sticker.copyWith(words: words, style: style);
    if (sticker.words == null) return to;
    final height = sticker.at.w * tall(sticker);
    return to.copyWith(at: to.at.copyWith(w: height / tall(to)));
  });

  void copySticker() {
    final from = sticker;
    if (from == null) return;
    final id = _newId();
    changePage(
      (page) => page.copyWith(
        stickers: [
          ...page.stickers,
          from.copyWith(
            id: id,
            at: from.at.copyWith(cx: from.at.cx + 22, cy: from.at.cy + 22),
          ),
        ],
        order: page.order.isEmpty ? null : [...page.order, id],
      ),
    );
    select(id);
  }

  void setBackground(String picture) {
    change(
      (look) => look.copyWith(
        color: look.background == null ? LookColor.picture : null,
        background: () =>
            look.background?.copyWith(picture: picture) ??
            LookBackground(picture: picture),
      ),
    );
    select(background);
  }

  /// Puts [picture] in place of every cover, or takes it away again.
  void setCover(String? picture) {
    final again = shows(LookPart.cover) && _look.picture == picture;
    dress(
      LookPart.cover,
      (look) => look.copyWith(
        picture: () => again ? null : picture,
        art: look.art == LookArt.words ? LookArt.cover : null,
      ),
    );
  }

  /// Whether the chosen part lies over all others.
  bool get isTop => _look.layout == LookLayout.free
      ? lookOrder(page).lastOrNull == _selected
      : sticker?.front ?? false;

  void toggleFront() {
    final name = _selected;
    if (name == null || name == background) return;
    final top = isTop;
    if (_look.layout != LookLayout.free) {
      if (isSticker(name)) {
        _changeSticker(name, (sticker) => sticker.copyWith(front: !top));
        return;
      }
      if (isFixed(name)) return;
    }
    change((look) {
      final apart = _apart(look);
      final page = apart.page(form);
      final order = lookOrder(page)..remove(name);
      top ? order.insert(0, name) : order.add(name);
      return apart.withPage(form, page.copyWith(order: order));
    });
  }

  /// Takes the chosen part off the player.
  void removeSelected() {
    final name = _selected;
    if (name == null) return;
    if (name == LookSlot.buttons && !_look.isLock) return;
    if (name == background) {
      change(
        (look) => look.copyWith(
          background: () => null,
          color: look.color == LookColor.picture ? LookColor.cover : null,
        ),
      );
      select(null);
      return;
    }
    changePage(
      (page) => page.copyWith(
        stickers: [
          for (final sticker in page.stickers)
            if (sticker.id != name) sticker,
        ],
        order: [
          for (final other in page.order)
            if (other != name) other,
        ],
        parts: switch (name) {
          LookSlot.cover => {...page.parts}..remove(LookPart.cover),
          LookSlot.title => {...page.parts}..remove(LookPart.title),
          LookSlot.line => {...page.parts}..remove(LookPart.timeline),
          LookSlot.parts => {
            for (final part in page.parts)
              if (!part.isButton) part,
          },
          LookSlot.volume => {...page.parts}..remove(LookPart.volume),
          LookSlot.lyric => {...page.parts}..remove(LookPart.lyricLine),
          LookSlot.next => {...page.parts}..remove(LookPart.nextSong),
          LookSlot.clock => {...page.parts}..remove(LookPart.clock),
          LookSlot.date => {...page.parts}..remove(LookPart.date),
          LookSlot.buttons => {...page.parts}..remove(LookPart.controls),
          LookSlot.lock => {...page.parts}..remove(LookPart.lock),
          _ => null,
        },
      ),
    );
    select(null);
  }

  /// Another player by chance, with nothing left as it was.
  void surprise() {
    T other<T>(List<T> values, T now) {
      final value = values[_random.nextInt(values.length)];
      return value == now
          ? values[(values.indexOf(value) + 1) % values.length]
          : value;
    }

    select(null);
    change((look) {
      if (!look.isLock) {
        look = _whole(look);
      } else if (page.parts.every(const {LookPart.clock}.contains)) {
        look = [
          LookPart.cover,
          LookPart.title,
          LookPart.timeline,
          if (form != LookForm.computer) LookPart.controls,
        ].fold(look, _with);
      }
      return look.copyWith(
        // A lock screen keeps its places: only what stands there changes.
        layout: look.isLock
            ? null
            : other(const [
                LookLayout.classic,
                LookLayout.panel,
                LookLayout.queue,
                LookLayout.large,
                LookLayout.side,
              ], look.layout),
        clock: look.clock?.copyWith(
          face: other(const [
            LookFace.round,
            LookFace.tall,
            LookFace.flip,
            LookFace.tubes,
            LookFace.dots,
          ], look.clock!.face),
          fill: other(LookFill.values, look.clock!.fill),
          weight: _random.nextDouble(),
          card: other(LookCard.values, look.clock!.card),
          glow: other(LookGlow.values, look.clock!.glow),
        ),
        art: other([
          for (final art in LookArt.values)
            if (!look.isLock || art != LookArt.words) art,
        ], look.art),
        title: other(LookTitle.values, look.title),
        line: other(LookLine.values, look.line),
        path: look.isLock ? null : other(LookPath.values, look.path),
        buttons: other(LookButtons.values, look.buttons),
        color: other(const [
          LookColor.cover,
          LookColor.strong,
          LookColor.app,
          LookColor.neutral,
        ], look.color),
        finishes: {
          for (final art in const [
            LookArt.cover,
            LookArt.disc,
            LookArt.cd,
            LookArt.tape,
            LookArt.words,
          ])
            art: LookFinish.of(
              art,
            ).elementAt(_random.nextInt(LookFinish.of(art).length)),
        },
      );
    });
  }
}
