import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/utils/look_curve.dart';

/// Where the parts of [look] stand on the page for [form] until they are
/// moved.
Map<String, LookItem> lookStartOf(PlayerLook look, LookForm form) =>
    (look.isLock ? lockLookStart : lookStart)[form]!;

/// The form a window of [size] shows a player in.
LookForm lookFormFor(Size size, {required bool computer}) =>
    size.width < size.height * 1.05
    ? LookForm.phone
    : computer
    ? LookForm.computer
    : LookForm.tablet;

/// A window's room for a player, as a page that is close to its form's own
/// size: parts keep their sizes on it, and the whole page is scaled.
@immutable
class LookStage {
  const LookStage._(this.form, this.lock, this.scale, this.page, this.origin);

  /// [top] is what the window's header takes, [bottom] its lower inset. A
  /// [lock] screen has no header and takes the whole window.
  factory LookStage.fit(
    LookForm form,
    Size window, {
    double top = 0,
    double bottom = 0,
    bool lock = false,
  }) {
    final header = headerOf(form, lock: lock);
    final foot = footOf(form, lock: lock);
    final room = math.max(window.height - top - bottom, 1.0);
    final scale = math
        .min(window.width / form.width, room / (form.height - header - foot))
        .clamp(.2, 2.0);
    final height = room / scale + header + foot;
    final own = form.width / form.height;
    final width = (window.width / scale).clamp(
      height * own * .9,
      height * own * 1.3,
    );
    return LookStage._(
      form,
      lock,
      scale,
      Size(width, height),
      Offset((window.width - width * scale) / 2, top - header * scale),
    );
  }

  final LookForm form;
  final bool lock;
  final double scale;
  final Size page;

  /// Where the page starts in the window, in the window's own units.
  final Offset origin;

  /// Where the header ends on a form's page, and what its foot keeps free.
  static double headerOf(LookForm form, {bool lock = false}) => lock
      ? 0
      : switch (form) {
          LookForm.phone => 94,
          LookForm.tablet => 84,
          LookForm.computer => 54,
        };
  static double footOf(LookForm form, {bool lock = false}) => lock
      ? 0
      : form == LookForm.computer
      ? 20
      : 24;

  double get _header => headerOf(form, lock: lock);

  double get _across => page.width / form.width;
  double get _down {
    final kept = _header + footOf(form, lock: lock);
    return (page.height - kept) / (form.height - kept);
  }

  /// [item] of the form's page on this one.
  LookItem place(LookItem item) {
    final header = _header;
    return item.copyWith(
      cx: item.cx * _across,
      cy: header + (item.cy - header) * _down,
      w: item.h == 0 ? null : item.w * _across,
      h: item.h == 0 ? null : item.h * _down,
    );
  }

  /// Where a point of the form's page is in the window.
  Offset pointOf(Offset point) =>
      origin +
      Offset(point.dx * _across, _header + (point.dy - _header) * _down) *
          scale;

  /// [place], the other way.
  LookItem lift(LookItem item) {
    final header = _header;
    return item.copyWith(
      cx: item.cx / _across,
      cy: header + (item.cy - header) / _down,
      w: item.h == 0 ? null : item.w / _across,
      h: item.h == 0 ? null : item.h / _down,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LookStage &&
      other.form == form &&
      other.lock == lock &&
      other.scale == scale &&
      other.page == page &&
      other.origin == origin;

  @override
  int get hashCode => Object.hash(form, lock, scale, page, origin);
}

/// The height of a song's row where text is [letters] as large as usual, and
/// of [rows] of them. Places people chose are kept for the usual size.
double lookRowHeight(double letters) => 60 + (letters - 1) * 40;
double lookRowsHeight(int rows, double letters) =>
    rows * (lookRowHeight(letters) + 3) - 3;
int lookRowsIn(double height, double letters) =>
    math.max(1, ((height + 3) / (lookRowHeight(letters) + 3)).round());

/// How tall a title of [size] with its artist gets in [width].
typedef LookTitleHeight = double Function(double width, double size, int lines);

/// Where every part of a player stands on a [LookStage]'s page.
@immutable
class LookLayoutResult {
  const LookLayoutResult({
    required this.items,
    required this.order,
    this.rail,
    this.titleLines = 3,
    this.timeInTitle = false,
    this.lyricInTitle = false,
    this.bareParts = false,
    this.partsInHeader = false,
    this.curved = false,
  });

  final Map<String, LookItem> items;

  /// Slots and sticker ids, the lowest first.
  final List<String> order;

  /// The strip behind the controls of [LookLayout.side].
  final Rect? rail;
  final int titleLines;

  /// The time under the artist, as a standing timeline leaves it no room.
  final bool timeInTitle;

  /// The line being sung in place of the artist.
  final bool lyricInTitle;

  /// The small buttons without a ground of their own.
  final bool bareParts;

  /// [LookLayout.large] has its small buttons beside the page's own.
  final bool partsInHeader;

  /// The timeline runs around the cover; its item is a [lookRing].
  final bool curved;
}

/// Whether [slot] shows on [page] of [look].
bool lookShows(
  PlayerLook look,
  LookPage page,
  String slot, {
  bool lyrics = true,
  bool upcoming = true,
}) => switch (slot) {
  LookSlot.cover => page.parts.contains(LookPart.cover),
  LookSlot.title => page.parts.contains(LookPart.title),
  LookSlot.line => page.parts.contains(LookPart.timeline),
  LookSlot.buttons => !look.isLock || page.parts.contains(LookPart.controls),
  LookSlot.parts => page.parts.any((part) => part.isButton),
  LookSlot.volume => page.parts.contains(LookPart.volume),
  LookSlot.lyric => lyrics && page.parts.contains(LookPart.lyricLine),
  LookSlot.next => upcoming && page.parts.contains(LookPart.nextSong),
  LookSlot.clock => page.parts.contains(LookPart.clock),
  LookSlot.date => page.parts.contains(LookPart.date),
  LookSlot.lock => page.parts.contains(LookPart.lock),
  _ => false,
};

/// What lies over what: [LookPage.order] where the page has one, with what is
/// new to it in its usual place.
List<String> lookOrder(LookPage page) {
  final usual = [
    for (final sticker in page.stickers)
      if (!sticker.front) sticker.id,
    LookSlot.cover,
    ...LookSlot.flat,
    for (final sticker in page.stickers)
      if (sticker.front) sticker.id,
  ];
  final order = [
    for (final name in page.order)
      if (usual.contains(name)) name,
  ];
  final front = {
    for (final sticker in page.stickers)
      if (sticker.front) sticker.id,
  };
  for (final (i, name) in usual.indexed) {
    if (order.contains(name)) continue;
    if (front.contains(name)) {
      order.add(name);
    } else {
      order.insert(i == 0 ? 0 : order.indexOf(usual[i - 1]) + 1, name);
    }
  }
  return order;
}

/// The cover that shows: a song without timed words has its own cover.
LookArt lookArtShown(PlayerLook look, {required bool lyrics}) =>
    look.art == LookArt.words && !lyrics ? LookArt.cover : look.art;

/// Lays out [look] on [stage]. [lyrics] is whether the song has timed words,
/// [upcoming] how many songs follow it, [letters] how much larger than usual
/// small text is.
LookLayoutResult layOutLook(
  PlayerLook look,
  LookStage stage, {
  required LookTitleHeight titleHeight,
  required bool lyrics,
  required int upcoming,
  double letters = 1,
}) {
  final page = look.page(stage.form);
  final art = lookArtShown(look, lyrics: lyrics);
  bool shows(String slot) =>
      lookShows(look, page, slot, lyrics: lyrics, upcoming: upcoming > 0);
  final order = lookOrder(page);
  final layout = look.layout;
  final curved = lookCurves(look, page);

  if (layout == LookLayout.free) {
    final start = lookStartOf(look, stage.form);
    LookItem own(String slot) => page.items[slot] ?? start[slot]!;
    LookItem at(String slot) => switch (slot) {
      LookSlot.cover when look.isLock => _edged(stage, own(slot), art.tall),
      LookSlot.line when look.isLock && shows(LookSlot.cover) => _onEdge(
        stage,
        own(slot),
        own(LookSlot.cover),
        art.tall,
      ),
      LookSlot.clock => fitLookClock(
        look.clock!,
        stage.place(own(slot)),
        stage.page.width,
      ),
      _ => stage.place(own(slot)),
    };
    return LookLayoutResult(
      order: order,
      curved: curved,
      items: {
        for (final slot in LookSlot.all)
          if (shows(slot))
            slot: curved && slot == LookSlot.line
                ? lookRing(
                    look,
                    art,
                    at(LookSlot.cover),
                    own: page.ring,
                    page: stage.page,
                  )
                : switch (slot) {
                    LookSlot.title => _withTitleHeight(at(slot), titleHeight, [
                      for (final other in LookSlot.flat)
                        if (other != slot &&
                            shows(other) &&
                            !(curved && other == LookSlot.line))
                          at(other),
                    ]),
                    LookSlot.date => switch (at(slot)) {
                      final item => item.copyWith(
                        cy: item.top + look.clock!.dateHeight(item.size) / 2,
                        h: look.clock!.dateHeight(item.size),
                      ),
                    },
                    LookSlot.next when letters > 1 => _withRows(
                      at(slot),
                      letters,
                      stage.page.height,
                    ),
                    _ => at(slot),
                  },
        for (final sticker in page.stickers)
          sticker.id: stage.place(sticker.at),
      },
    );
  }

  final arranged = _Arranged(
    look: look,
    art: art,
    form: stage.form,
    size: stage.page,
    shows: shows,
    buttons: page.parts.where((part) => part.isButton).length,
    upcoming: upcoming,
    titleHeight: titleHeight,
    curved: curved,
    letters: letters,
  );
  switch (layout) {
    case LookLayout.large:
      arranged.large();
    case LookLayout.side:
      arranged.side();
    // Without a next song the list would leave the page empty.
    case LookLayout.panel when stage.form == LookForm.phone && upcoming > 0:
      arranged.panel(top: 64, list: true);
    default:
      arranged.classic();
  }
  return arranged.result(order, {
    for (final sticker in page.stickers) sticker.id: stage.place(sticker.at),
  });
}

/// The side of its page a part keeps to when it needs less than its room:
/// 0 left, .5 the middle, 1 right.
double lookSideOf(LookItem item, double pageWidth) =>
    (item.cx / pageWidth * 3 - 1).clamp(0.0, 1.0);

/// How large the digits or the hands of [clock] get in [room].
Size lookClockSize(LookClock clock, Size room) {
  final ratio = clock.face.ratio(clock.face.flowIn(room));
  if (ratio == null || room.isEmpty) return room;
  final width = math.min(room.width, room.height / ratio);
  return Size(width, width * ratio);
}

/// A clock in the room of [item], as large as its digits can get there.
LookItem fitLookClock(LookClock clock, LookItem item, double pageWidth) {
  final Size(:width, :height) = lookClockSize(clock, Size(item.w, item.h));
  final spare = item.w - width;
  final side = clock.face == LookFace.hands ? .5 : lookSideOf(item, pageWidth);
  return item.copyWith(
    cx: item.left + spare * side + width / 2,
    cy: item.top + height / 2,
    w: width,
    h: height,
  );
}

/// How far a cover may be from the edge of its page to lie on it.
const _onEdgeWithin = 1.5;

/// A cover that fills its page from side to side does so in any window.
LookItem _edged(LookStage stage, LookItem item, double tall) {
  final placed = stage.place(item);
  if (item.turn != 0) return placed;
  final form = stage.form;
  final half = item.w * tall / 2;
  // One that reaches past an edge is as large as people made it.
  bool on(double edge, double at) => (edge - at).abs() <= _onEdgeWithin;
  final left = on(item.cx - item.w / 2, 0);
  final right = on(item.cx + item.w / 2, form.width);
  final top = on(item.cy - half, 0);
  final bottom = on(item.cy + half, form.height);
  final page = stage.page;
  final width = left && right
      ? page.width
      : top && bottom
      ? page.height / tall
      : item.w;
  final height = width * tall;
  return placed.copyWith(
    w: width,
    cx: left
        ? width / 2
        : right
        ? page.width - width / 2
        : null,
    // A wider one is cut at the top, not over what is below it.
    cy: top
        ? (width > item.w && !bottom ? item.w * tall : height) - height / 2
        : bottom
        ? page.height - height / 2
        : null,
  );
}

/// A timeline that runs along the edge of the cover stays on it.
LookItem _onEdge(LookStage stage, LookItem item, LookItem cover, double tall) {
  final placed = stage.place(item);
  final shown = _edged(stage, cover, tall);
  if (cover.turn != 0) return placed;
  final standing = item.standing;
  final from = standing
      ? cover.cx + cover.w / 2 - item.cx
      : cover.cy + cover.w * tall / 2 - item.cy;
  if (from.abs() > 6) return placed;
  return standing
      ? placed.copyWith(cx: shown.cx + shown.w / 2 - from)
      : placed.copyWith(cy: shown.cy + shown.w * tall / 2 - from);
}

/// The strip over a standing panel's cover, for its own two buttons.
const double standingPanelHead = 52;

/// Where the words or the queue begin in a standing panel: the cover and the
/// title stand between the two buttons then.
const double standingPanelInside = 68;

/// Lays out the docked player of [LookLayout.panel], [width] wide on a page
/// of its own, and tells how tall it gets.
({LookLayoutResult layout, double height}) layOutPanel(
  PlayerLook look,
  LookForm form, {
  required double width,
  required LookTitleHeight titleHeight,
  required bool lyrics,
  required int upcoming,
  bool small = false,
  double? room,
  double letters = 1,
}) {
  final page = look.page(form);
  final arranged = _Arranged(
    look: look,
    art: lookArtShown(look, lyrics: false),
    form: form,
    size: Size(width, room ?? form.height),
    shows: (slot) =>
        slot != LookSlot.lyric &&
        lookShows(
          look,
          page,
          slot,
          upcoming: upcoming > 0 && form != LookForm.phone,
        ),
    buttons: page.parts.where((part) => part.isButton).length,
    upcoming: upcoming,
    titleHeight: titleHeight,
    letters: letters,
  );
  final height = form == LookForm.phone
      ? arranged.panel(top: 0)
      : arranged.standingPanel(small: small);
  return (
    layout: arranged.result([LookSlot.cover, ...LookSlot.flat], const {}),
    height: height,
  );
}

/// The size of the letters in which a title is no taller than [room], from
/// [size] down to [least], and its height.
({double height, double size}) _sizeIn(
  double room,
  double size,
  double least,
  double Function(double size) heightOf,
) {
  var fontSize = size;
  var height = heightOf(fontSize);
  while (height > room && fontSize > least) {
    // Fewer lines may do with a little less already.
    fontSize = math.max(least, fontSize * (room / height).clamp(.8, .95));
    height = heightOf(fontSize);
  }
  return (height: height, size: fontSize);
}

/// A title from its top down, in smaller letters where a long one would run
/// into one of [others] below it.
LookItem _withTitleHeight(
  LookItem item,
  LookTitleHeight titleHeight,
  List<LookItem> others,
) {
  var room = double.infinity;
  for (final other in others) {
    final beside =
        other.left + other.w <= item.left || other.left >= item.left + item.w;
    final under = other.top - item.top;
    if (!beside && under > item.size * 1.6) room = math.min(room, under);
  }
  final (:height, :size) = _sizeIn(
    room,
    item.size,
    math.max(18, item.size * .5),
    (size) => titleHeight(item.w, size, 3),
  );
  return item.copyWith(cy: item.top + height / 2, h: height, size: size);
}

/// The height of the open song in [LookLayout.queue].
double lookQueueHeight(LookForm form, Set<LookPart> parts, double letters) {
  final more = (letters - 1) * 48;
  return switch (form) {
    LookForm.phone => parts.contains(LookPart.volume) ? 352 : 312,
    LookForm.tablet => 348 + more,
    LookForm.computer => 372 + more,
  };
}

/// Where the parts of the open song in [LookLayout.queue] stand in its box,
/// [width] wide.
Map<String, LookItem> layOutQueueSong(
  PlayerLook look,
  LookForm form, {
  required double width,
  required LookTitleHeight titleHeight,
  double letters = 1,
}) {
  final page = look.page(form);
  final art = lookArtShown(look, lyrics: false);
  final height = lookQueueHeight(form, page.parts, letters);
  bool shows(String slot) => lookShows(look, page, slot);
  LookItem title(double x, double y, double width, double size) =>
      LookItem.box(x, y, width, titleHeight(width, size, 2), size: size);
  LookItem cover(double side) =>
      LookItem.box(16, 16 + side * (1 - art.tall) / 2, side, side * art.tall);
  final volume = shows(LookSlot.volume);
  if (form == LookForm.phone) {
    final base = height - 150 - (volume ? 40 : 0);
    final x = shows(LookSlot.cover) ? 144.0 : 20.0;
    return {
      if (shows(LookSlot.cover)) LookSlot.cover: cover(112),
      if (shows(LookSlot.title))
        LookSlot.title: title(x, 14, width - x - 16, 27),
      if (shows(LookSlot.line))
        LookSlot.line: LookItem.box(20, base - 22, width - 40, 44),
      LookSlot.buttons: LookItem.box(16, base + 52, width - 32, 80),
      if (volume) LookSlot.volume: LookItem.box(20, base + 138, width - 40, 44),
    };
  }
  final side = height - 32;
  final x = shows(LookSlot.cover) ? 48 + side : 32.0;
  final room = width - x - 32;
  final keys = math.min(380.0, room * .5);
  final buttons = page.parts
      .where((part) => part.isButton && part != LookPart.upNext)
      .length;
  final slider = volume ? 200.0 : 0.0;
  final tools = math.min(room - keys - 24 - slider, buttons * 60.0);
  return {
    if (shows(LookSlot.cover)) LookSlot.cover: cover(side),
    if (shows(LookSlot.title)) LookSlot.title: title(x, 20, room, 45),
    if (shows(LookSlot.line))
      LookSlot.line: LookItem.box(x, height - 176, room, 44),
    LookSlot.buttons: LookItem.box(x, height - 84, keys, 68),
    if (buttons > 0 && tools > 40)
      LookSlot.parts: LookItem.box(x + keys + 24, height - 76, tools, 52),
    if (volume && room - keys - 24 - tools >= slider)
      LookSlot.volume: LookItem.box(
        x + room - slider + 16,
        height - 72,
        slider - 16,
        44,
      ),
  };
}

/// The same songs in taller rows, from the same place down, or up where the
/// page ends.
LookItem _withRows(LookItem item, double letters, double page) {
  final height = lookRowsHeight(lookRowsIn(item.h, 1), letters);
  final end = math.max(item.top + item.h, page - 12);
  final top = math.min(item.top, end - height);
  return item.copyWith(cy: top + height / 2, h: height);
}

/// The place of [item], as a layout gave it to the songs that follow, for the
/// usual text size.
LookItem lookPlainRows(LookItem item, double letters) {
  if (letters == 1) return item;
  final height = lookRowsHeight(lookRowsIn(item.h, letters), 1);
  return item.copyWith(cy: item.top + height / 2, h: height);
}

class _Arranged {
  _Arranged({
    required this.look,
    required this.art,
    required this.form,
    required this.size,
    required this.shows,
    required this.buttons,
    required this.upcoming,
    required this.titleHeight,
    this.curved = false,
    this.letters = 1,
  });

  final PlayerLook look;
  final LookArt art;
  final LookForm form;
  final Size size;
  final bool Function(String slot) shows;
  final int buttons;
  final int upcoming;
  final LookTitleHeight titleHeight;

  /// The timeline goes around the cover and needs no room of its own.
  final bool curved;

  /// See [layOutLook].
  final double letters;

  final items = <String, LookItem>{};
  Rect? rail;
  int titleLines = 3;
  bool timeInTitle = false;
  bool lyricInTitle = false;
  bool bareParts = false;
  bool partsInHeader = false;

  double get w => size.width;
  double get h => size.height;
  double get _row => lookRowHeight(letters);
  double get _step => _row + 3;

  /// Whether a straight timeline shows.
  bool get _lined => shows(LookSlot.line) && !curved;

  LookLayoutResult result(List<String> order, Map<String, LookItem> stickers) =>
      LookLayoutResult(
        items: {...items, ...stickers},
        order: order,
        rail: rail,
        titleLines: titleLines,
        timeInTitle: timeInTitle,
        lyricInTitle: lyricInTitle,
        bareParts: bareParts,
        partsInHeader: partsInHeader,
        curved: curved,
      );

  void _box(
    String slot,
    double x,
    double y,
    double width,
    double height, {
    double size = 0,
  }) => items[slot] = LookItem.box(x, y, width, height, size: size);

  /// The cover as large as it fits into a room, by default in its middle; a
  /// timeline around it fits in as well. Hands back how wide the cover is, or
  /// how tall both are.
  double _cover(
    double x,
    double y,
    double width,
    double height, {
    double ax = .5,
    double ay = .5,
  }) {
    if (curved) {
      // Its line may come closer to the page's edge than a cover.
      final (:cover, :ring, :used) = lookFitRing(
        look,
        art,
        Rect.fromLTWH(x, y, width, math.max(60, height)).inflate(12),
        ax: ax,
        ay: ay,
        letters: letters,
      );
      items[LookSlot.cover] = cover;
      items[LookSlot.line] = ring;
      return used.height - 12;
    }
    if (!shows(LookSlot.cover) || height < 24) return 0;
    if (art == LookArt.words) {
      final tall = math.min(height, width * 1.4);
      items[LookSlot.cover] = LookItem(
        cx: x + width / 2,
        cy: y + (height - tall) * ay + tall / 2,
        w: width,
        h: tall,
      );
      return width;
    }
    final side = math.min(width, height / art.tall);
    items[LookSlot.cover] = LookItem(
      cx: x + (width - side) * ax + side / 2,
      cy: y + (height - side * art.tall) * ay + side * art.tall / 2,
      w: side,
    );
    return side;
  }

  double _title(double width, double fontSize) =>
      shows(LookSlot.title) ? titleHeight(width, fontSize, titleLines) : 0;

  /// As [_title], in smaller letters where [room] is too low for these.
  ({double height, double size}) _titleIn(
    double width,
    double size,
    double room,
  ) => _sizeIn(room, size, 24, (size) => _title(width, size));

  void classic() {
    final phone = form == LookForm.phone;
    final tablet = form == LookForm.tablet;
    final k = w / form.width;
    final x = phone ? 24.0 : (tablet ? 656 : 808) * k;
    final width = phone ? w - 48 : w - x - (tablet ? 48 : 64);
    final top = phone
        ? 104.0
        : tablet
        ? 112.0
        : 96.0;
    var b = phone
        ? h - 33
        : tablet
        ? h - 76
        : h - 78;
    if (shows(LookSlot.next)) {
      _box(LookSlot.next, x - 4, b - _row, width + 8, _row);
      b -= _row + 16;
    }
    if (shows(LookSlot.parts)) {
      final tall = phone ? 54.0 : 52.0;
      _box(LookSlot.parts, x, b - tall, width, tall);
      b -= tall + (phone ? 18 : 20);
    }
    if (shows(LookSlot.volume)) {
      _box(LookSlot.volume, x, b - 46, width, 44);
      b -= 46;
    }
    final tall = phone ? 88.0 : 92.0;
    _box(LookSlot.buttons, x, b - tall, width, tall);
    b -= tall + 26;
    if (_lined) {
      _box(LookSlot.line, x, b - 56, width, 44);
      b -= look.line == LookLine.sound ? 66 : 62;
    }
    titleLines = phone ? 2 : 3;
    final fontSize = phone
        ? 36.0
        : tablet
        ? 58.0
        : 64.0;
    if (phone) {
      if (shows(LookSlot.lyric) && art != LookArt.words) {
        _box(LookSlot.lyric, x, b - 28, width, 36);
        b -= 32;
      }
      final title = _title(width, fontSize);
      if (title > 0) {
        _box(LookSlot.title, x, b - title, width, title, size: fontSize);
        b -= title + 20;
      }
      _cover(x, top, width, b - top);
      return;
    }
    final left = tablet ? 48.0 : 60.0;
    final coverTop = tablet ? 112.0 : 84.0;
    _cover(
      left,
      coverTop,
      x - left - (tablet ? 40 : 48),
      h - (tablet ? 176 : 144),
    );
    final title = _title(width, fontSize);
    final sings = shows(LookSlot.lyric) && b - top - title > 130;
    if (title > 0) {
      _box(
        LookSlot.title,
        x,
        sings ? top + 8 : math.max(top, b - title),
        width,
        title,
        size: fontSize,
      );
    }
    if (sings) {
      final y = top + title + 26;
      _box(LookSlot.lyric, x, y, width, b - y - 8);
    }
  }

  void large() {
    final phone = form == LookForm.phone;
    lyricInTitle = shows(LookSlot.lyric);
    partsInHeader = shows(LookSlot.parts);
    titleLines = phone ? 3 : 4;
    if (form == LookForm.computer) {
      final cover = curved
          ? math.min(680 * w / form.width, h - 64 - 132)
          : math.min(568 * w / form.width, h - 332);
      final x = 48 + cover + 48;
      final width = w - x - 48;
      _cover(48, 64, cover, cover, ax: 0);
      final bottom = 64 + cover - 124;
      final lineTop = h - 236;
      _box(LookSlot.buttons, x, bottom, width, 124);
      final (height: title, size: fontSize) = _titleIn(width, 132, bottom - 80);
      if (title > 0) {
        _box(LookSlot.title, x - 2, 56, width, title, size: fontSize);
      }
      if (_lined) _box(LookSlot.line, 48, lineTop, w - 96, 104);
      if (shows(LookSlot.next)) {
        final y = h - 72 - _row / 2;
        _box(LookSlot.next, 48, y, math.min(700, w * .5), _row);
      }
      if (shows(LookSlot.volume)) {
        _box(LookSlot.volume, w - 308, h - 94, 260, 44);
      }
      return;
    }
    if (phone) {
      final bottom = (curved ? 500 : 404) + (h - form.height) * .5;
      final gap = curved ? 32 : 18;
      final least = shows(LookSlot.cover) ? 84.0 : 0.0;
      final (height: title, size: fontSize) = _titleIn(
        w - 48,
        58,
        bottom - 104 - gap - least,
      );
      _cover(
        24,
        104,
        w - 48,
        (bottom - 104 - title - gap)
            .clamp(least, curved ? 340 : 220)
            .toDouble(),
        ax: 0,
        ay: 0,
      );
      if (title > 0) {
        _box(LookSlot.title, 22, bottom - title, w - 48, title, size: fontSize);
      }
      if (_lined) _box(LookSlot.line, 12, bottom + 20, w - 24, 76);
      final top = bottom + (curved ? 24 : 112);
      _box(LookSlot.buttons, 12, top, w - 24, h - 47 - top);
      return;
    }
    final x = w * 632 / form.width;
    final bottom = h - (curved ? 56 : 188);
    final least = shows(LookSlot.cover) ? 120.0 : 0.0;
    final (height: title, size: fontSize) = _titleIn(
      x - 76,
      92,
      bottom - 130 - least,
    );
    _cover(
      40,
      100,
      x - 76,
      (bottom - 130 - title).clamp(least, curved ? 480 : 330).toDouble(),
      ax: 0,
      ay: 0,
    );
    if (title > 0) {
      _box(LookSlot.title, 38, bottom - title, x - 76, title, size: fontSize);
    }
    _box(LookSlot.buttons, x, 100, w - x - 32, h - (curved ? 148 : 284));
    if (_lined) _box(LookSlot.line, 32, h - 152, w - 64, 104);
  }

  void side() {
    final phone = form == LookForm.phone;
    final tablet = form == LookForm.tablet;
    timeInTitle = !curved;
    bareParts = true;
    final strip = phone ? 80.0 : 104.0;
    final top = phone
        ? 104.0
        : tablet
        ? 96.0
        : 64.0;
    final bottom = phone ? h - 39 : h - (tablet ? 36 : 32);
    double flip(double x, double width) => look.leftHand ? w - x - width : x;
    final railX = flip(w - strip - (phone ? 12 : 32), strip);
    rail = Rect.fromLTWH(railX, top, strip, bottom - top);
    final wide = strip - 16;
    final transport = math.min(
      phone
          ? 372.0
          : tablet
          ? 330.0
          : 400.0,
      (bottom - top) * .55,
    );
    _box(LookSlot.buttons, railX + 8, bottom - 8 - transport, wide, transport);
    if (shows(LookSlot.parts)) {
      final room = bottom - top - transport - 28;
      _box(
        LookSlot.parts,
        railX + 8,
        top + 8,
        wide,
        math.min(room, buttons * (phone ? 58.0 : 60.0)),
      );
    }
    if (_lined) {
      final x = flip(w - strip - (phone ? 38 : 78) - 22, 44);
      _box(LookSlot.line, x, top + 14, 44, bottom - top - 28);
    }
    final width =
        w -
        strip -
        (phone
            ? 88
            : tablet
            ? 148
            : 168) +
        (curved ? (phone ? 36 : 44) : 0);
    final x = flip(
      phone
          ? 20
          : tablet
          ? 44
          : 56,
      width,
    );
    final sings = shows(LookSlot.lyric) && art != LookArt.words;
    if (phone) {
      final room = art == LookArt.words
          ? 320.0
          : curved
          ? width * 1.1
          : width * art.tall;
      final used = _cover(x, top, width, room, ay: 0);
      final cover = curved ? used : room;
      var y = shows(LookSlot.cover) ? top + cover + 18 : top;
      final title = _title(width, 36);
      // The time stands under the artist.
      final time = timeInTitle ? 24 * letters : 0;
      if (title > 0) {
        _box(LookSlot.title, x, y, width, title + time, size: 36);
        y += title + time + 14;
      }
      var end = bottom;
      if (shows(LookSlot.next)) {
        final fits = ((bottom - y - (sings ? 100 : 0)) / _step).floor();
        final rows = math.min(math.min(sings ? 1 : 3, upcoming), fits);
        if (rows > 0) {
          final tall = lookRowsHeight(rows, letters);
          _box(LookSlot.next, x, bottom - tall, width, tall);
          end = bottom - tall - 13;
        }
      }
      if (sings && end - y > 60) {
        _box(LookSlot.lyric, x, y, width, end - y);
      }
      return;
    }
    final cover = math.min(
      (tablet ? 520 : 640) * w / form.width,
      bottom - top - 108,
    );
    final gap = tablet ? 40.0 : 56.0;
    _cover(x, top, cover, cover);
    final titleX = x + cover + gap;
    final titleWidth = width - cover - gap - 8;
    final title = _title(titleWidth, tablet ? 52 : 64);
    if (title > 0) {
      _box(
        LookSlot.title,
        titleX,
        top,
        titleWidth,
        title + (timeInTitle ? 30 * letters : 0),
        size: tablet ? 52 : 64,
      );
    }
    if (sings) {
      final y = top + (title > 0 ? title + 24 + 30 * letters : 0);
      if (top + cover - y > 60) {
        _box(LookSlot.lyric, titleX, y, titleWidth, top + cover - y);
      }
    }
    final under = top + cover + (bottom - top - cover) / 2;
    if (shows(LookSlot.next)) {
      _box(LookSlot.next, x, under - _row / 2, cover, _row);
    }
    if (shows(LookSlot.volume)) {
      _box(LookSlot.volume, x + width - 228, under - 22, 220, 44);
    }
  }

  /// The phone's panel, from [top] of the page; as a page of its own, with
  /// the songs that follow under it ([list]).
  double panel({required double top, bool list = false}) {
    titleLines = 1;
    var x = 24.0;
    if (shows(LookSlot.cover)) {
      _cover(24, top + 36, 84, 84);
      x = 124;
    }
    if (shows(LookSlot.title)) {
      final width = w - x - (list ? 24 : 64);
      final title = _title(width, 24);
      _box(LookSlot.title, x, top + 78 - title / 2, width, title, size: 24);
    }
    var y = top + 134;
    if (shows(LookSlot.line)) {
      _box(LookSlot.line, 24, y, w - 48, 44);
      y += 78;
    }
    _box(LookSlot.buttons, 24, y, w - 48, 72);
    y += 72;
    if (shows(LookSlot.volume)) {
      _box(LookSlot.volume, 24, y + 6, w - 48, 44);
      y += 48;
    }
    if (shows(LookSlot.parts)) {
      _box(LookSlot.parts, 24, y + 16, w - 48, 54);
      y += 70;
    }
    if (list && upcoming > 0) {
      final rows = math.min(((h - 24 - y - 28) / _step).floor(), upcoming);
      if (rows > 0) {
        final tall = lookRowsHeight(rows, letters);
        _box(LookSlot.next, 12, y + 28, w - 24, tall);
      }
    }
    return y + 20;
  }

  /// The panel beside the page of a tablet or a computer. With [small] the
  /// words or the queue take most of it: the cover and the title stand between
  /// the panel's own buttons, and the controls at its end.
  double standingPanel({required bool small}) {
    titleLines = 1;
    const top = standingPanelHead;
    final double y0;
    var volume = shows(LookSlot.volume);
    // The controls take less room while a list needs it.
    final (time, keys, gap, tools) = small
        ? (70 + (letters - 1) * 16, 56.0, 10.0, 46.0)
        : (78.0, 72.0, 20.0, 50.0);
    if (small) {
      _cover(60, 8, 48, 48, ax: 0);
      final x = shows(LookSlot.cover) ? 120.0 : 60.0;
      final width = w - x - 58;
      final title = _title(width, 20);
      if (title > 0) {
        _box(LookSlot.title, x, 32 - title / 2, width, title, size: 20);
      }
      final controls =
          (shows(LookSlot.line) ? time : 0) +
          keys +
          (shows(LookSlot.parts) ? gap + tools : 0) +
          12;
      volume = volume && h - controls - 60 > standingPanelInside + 260;
      y0 = h - controls - (volume ? 60.0 : 0);
    } else {
      final more = (letters - 1) * 44;
      final side = math.min(w - 48, h - 372 - top - more);
      _cover((w - side) / 2, top, side, side);
      final title = _title(w - 48, 27);
      if (title > 0) {
        _box(LookSlot.title, 24, top + side + 18, w - 48, title, size: 27);
      }
      y0 = top + side + 84 + more;
    }
    var y = y0;
    if (shows(LookSlot.line)) {
      _box(LookSlot.line, 24, y, w - 48, 44);
      y += time;
    }
    _box(LookSlot.buttons, 24, y, w - 48, keys);
    y += keys;
    if (shows(LookSlot.parts)) {
      _box(LookSlot.parts, 24, y + gap, w - 48, tools);
      y += gap + tools;
    }
    if (volume && h - y >= 60) {
      _box(LookSlot.volume, 24, y + 12, w - 48, 44);
      y += 60;
    }
    if (!small && shows(LookSlot.next) && h - y > _row + 32) {
      _box(LookSlot.next, 16, h - _row - 16, w - 32, _row);
    }
    return h;
  }
}
