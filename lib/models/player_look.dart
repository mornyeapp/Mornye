import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mornye/models/look_clock.dart';

/// Where a player's parts stand.
enum LookLayout { classic, panel, queue, large, side, free }

/// What stands for the song's cover.
enum LookArt {
  cover,
  record,
  deck,
  disc,
  cd,
  tape,
  words;

  /// Its height for a width of 1.
  double get tall => switch (this) {
    LookArt.record => .8,
    LookArt.tape => .637,
    _ => 1,
  };

  bool get round => this == disc || this == cd;

  /// The middle and the radius of the disc a circle can follow, for a width
  /// of 1. A record is half in its sleeve.
  (double, double, double)? get disk => switch (this) {
    LookArt.disc || LookArt.cd => const (.5, .5, .49),
    LookArt.deck => const (.47, .53, .47),
    _ => null,
  };

  /// Whose finish it takes: a record and a turntable carry the same disc.
  LookArt get finishOf => switch (this) {
    LookArt.record || LookArt.deck => LookArt.disc,
    _ => this,
  };
}

/// What a cover, disc, cassette or lyric is made of.
enum LookFinish {
  soft(LookArt.cover),
  sharp(LookArt.cover),
  print(LookArt.cover),
  black(LookArt.disc),
  color(LookArt.disc),
  clear(LookArt.disc),
  picture(LookArt.disc),
  printed(LookArt.cd),
  silver(LookArt.cd),
  tapeDark(LookArt.tape),
  tapeColor(LookArt.tape),
  tapeClear(LookArt.tape),
  tapeCream(LookArt.tape),
  wordsLeft(LookArt.words),
  wordsMiddle(LookArt.words);

  const LookFinish(this.art);

  final LookArt art;

  static Iterable<LookFinish> of(LookArt art) =>
      values.where((finish) => finish.art == art.finishOf);
}

enum LookTitle { plain, light, heavy, round }

enum LookLine { wave, straight, bar, sound }

/// The way a timeline runs: straight, or around the cover.
enum LookPath { line, circle, arc, edge }

enum LookButtons { soft, round, joined, plain }

enum LookColor { cover, strong, app, neutral, picture }

/// The parts people add to a player or take away.
enum LookPart {
  cover,
  title,
  timeline,
  clock,
  date,
  controls,
  lock,
  lyrics,
  favorite,
  upNext,
  shuffle,
  repeat,
  devices,
  sleepTimer,
  speed,
  gain,
  volume,
  lyricLine,
  nextSong,
  quality;

  /// Whether it is one of the small buttons.
  bool get isButton => index >= lyrics.index && index <= gain.index;

  static final buttons = values.where((part) => part.isButton).toList();

  /// What only a lock screen has. A player always has its [controls].
  static const _ofLock = {clock, date, controls, lock, favorite};

  static const _alsoOfLock = {
    cover,
    title,
    timeline,
    lyrics,
    shuffle,
    repeat,
    lyricLine,
    nextSong,
  };

  /// Whether a lock screen, or else a player, can have it. A computer left
  /// alone has no buttons: the first touch closes the page.
  bool isFor(LookForm form, {required bool lock}) {
    if (!lock) return !_ofLock.contains(this);
    if (!_ofLock.contains(this) && !_alsoOfLock.contains(this)) return false;
    return form != LookForm.computer ||
        !isButton && this != controls && this != LookPart.lock;
  }
}

/// The kinds of window a player is laid out for, each on a page of its own
/// size. A wide window of a computer holds more than a tablet's.
enum LookForm {
  phone(412, 915),
  tablet(1280, 800),
  computer(1440, 900);

  const LookForm(this.width, this.height);

  final double width;
  final double height;
}

/// The names of the parts that stand on the page. A picture goes by its id.
abstract final class LookSlot {
  static const cover = 'cover';
  static const title = 'title';
  static const line = 'line';
  static const buttons = 'btn';
  static const parts = 'parts';
  static const volume = 'volume';
  static const lyric = 'live';
  static const next = 'nextsong';
  static const clock = 'clock';
  static const date = 'date';
  static const lock = 'lock';

  /// All but the cover, which has a middle and a turn instead of a box.
  static const flat = [
    clock,
    date,
    line,
    title,
    buttons,
    parts,
    volume,
    lyric,
    next,
    lock,
  ];
  static const all = [cover, ...flat];
}

double _number(Object? value, double fallback) =>
    value is num && value.isFinite ? value.toDouble() : fallback;

/// [_number] kept within what a page can draw, for looks that come from
/// someone else.
double _place(Object? value, [double most = 4000]) =>
    _number(value, 0).clamp(-most, most);

/// Words that can be drawn: no halves of a letter, and not without end. One
/// letter people see can be several of [most].
String? _words(Object? value, int most) => value is! String
    ? null
    : String.fromCharCodes(
        value.runes
            .where((letter) => letter < 0xD800 || letter > 0xDFFF)
            .take(most * 8),
      );

T _named<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.firstWhere((value) => value.name == name, orElse: () => fallback);

/// Where a part stands on its form's page: its middle and its size.
@immutable
class LookItem {
  const LookItem({
    required this.cx,
    required this.cy,
    required this.w,
    this.h = 0,
    this.turn = 0,
    this.size = 0,
    this.align = 0,
  });

  /// A part by its top left corner.
  const LookItem.box(
    double x,
    double y,
    this.w,
    this.h, {
    this.size = 0,
    this.align = 0,
  }) : cx = x + w / 2,
       cy = y + h / 2,
       turn = 0;

  /// A cover or a picture, turned by [degrees].
  const LookItem.spot(this.cx, this.cy, this.w, [double degrees = 0])
    : h = 0,
      size = 0,
      align = 0,
      turn = degrees * math.pi / 180;

  final double cx;
  final double cy;
  final double w;

  /// 0 for a cover or a picture, whose height follows from what it shows.
  final double h;
  final double turn;

  /// The title's letters, and where they stand: 0 left, .5 middle, 1 right.
  final double size;
  final double align;

  double get left => cx - w / 2;
  double get top => cy - h / 2;
  bool get standing => h > w;

  LookItem copyWith({
    double? cx,
    double? cy,
    double? w,
    double? h,
    double? turn,
    double? size,
    double? align,
  }) => LookItem(
    cx: cx ?? this.cx,
    cy: cy ?? this.cy,
    w: w ?? this.w,
    h: h ?? this.h,
    turn: turn ?? this.turn,
    size: size ?? this.size,
    align: align ?? this.align,
  );

  Map<String, Object> toJson() => {
    'cx': cx,
    'cy': cy,
    'w': w,
    if (h != 0) 'h': h,
    if (turn != 0) 'turn': turn,
    if (size != 0) 'size': size,
    if (align != 0) 'align': align,
  };

  static LookItem? fromJson(Object? json) {
    if (json is! Map) return null;
    final w = _place(json['w']);
    if (w <= 0) return null;
    return LookItem(
      cx: _place(json['cx']),
      cy: _place(json['cy']),
      w: w,
      h: math.max(0, _place(json['h'])),
      turn: _place(json['turn'], 360),
      size: math.max(0, _place(json['size'], 400)),
      align: _place(json['align'], 1),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LookItem &&
      other.cx == cx &&
      other.cy == cy &&
      other.w == w &&
      other.h == h &&
      other.turn == turn &&
      other.size == size &&
      other.align == align;

  @override
  int get hashCode => Object.hash(cx, cy, w, h, turn, size, align);
}

enum StickerStyle { plain, sticker, print, tape, label, paper }

/// A picture or a few words laid on the player.
@immutable
class LookSticker {
  const LookSticker({
    required this.id,
    required this.at,
    required this.style,
    this.picture,
    this.words,
    this.front = true,
  });

  final String id;
  final LookItem at;
  final StickerStyle style;

  /// The picture's id, or null for [words].
  final String? picture;
  final String? words;

  /// Over the player's parts, or under them until it is moved.
  final bool front;

  /// The most letters of [words].
  static const mostWords = 120;

  static const pictureStyles = [
    StickerStyle.plain,
    StickerStyle.sticker,
    StickerStyle.print,
    StickerStyle.tape,
  ];
  static const wordStyles = [
    StickerStyle.plain,
    StickerStyle.label,
    StickerStyle.paper,
  ];

  LookSticker copyWith({
    String? id,
    LookItem? at,
    StickerStyle? style,
    String? words,
    bool? front,
  }) => LookSticker(
    id: id ?? this.id,
    at: at ?? this.at,
    style: style ?? this.style,
    picture: picture,
    words: words ?? this.words,
    front: front ?? this.front,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'at': at.toJson(),
    'style': style.name,
    'picture': ?picture,
    'words': ?words,
    if (!front) 'front': false,
  };

  static LookSticker? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final at = LookItem.fromJson(json['at']);
    final picture = json['picture'];
    final words = json['words'];
    if (id is! String || at == null) return null;
    if (picture is! String && words is! String) return null;
    return LookSticker(
      id: id,
      at: at,
      style: _named(StickerStyle.values, json['style'], StickerStyle.plain),
      picture: picture is String ? picture : null,
      words: _words(words, mostWords),
      front: json['front'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LookSticker &&
      other.id == id &&
      other.at == at &&
      other.style == style &&
      other.picture == picture &&
      other.words == words &&
      other.front == front;

  @override
  int get hashCode => Object.hash(id, at, style, picture, words, front);
}

/// The picture behind a player.
@immutable
class LookBackground {
  const LookBackground({
    required this.picture,
    this.zoom = 1,
    this.dx = 0,
    this.dy = 0,
    this.fade = .28,
    this.blur = 0,
    this.tint = false,
  });

  final String picture;

  /// 1 fills the page, up to [maxZoom].
  final double zoom;

  /// Which part of the picture shows, from -1 to 1.
  final double dx;
  final double dy;

  /// How much of the page's own colour lies over it, and how soft it is.
  final double fade;
  final double blur;

  /// Drawn in the player's own colour.
  final bool tint;

  static const maxZoom = 3.0;
  static const maxFade = .85;

  LookBackground copyWith({
    String? picture,
    double? zoom,
    double? dx,
    double? dy,
    double? fade,
    double? blur,
    bool? tint,
  }) => LookBackground(
    picture: picture ?? this.picture,
    zoom: zoom ?? this.zoom,
    dx: dx ?? this.dx,
    dy: dy ?? this.dy,
    fade: fade ?? this.fade,
    blur: blur ?? this.blur,
    tint: tint ?? this.tint,
  );

  Map<String, Object> toJson() => {
    'picture': picture,
    'zoom': zoom,
    'dx': dx,
    'dy': dy,
    'fade': fade,
    'blur': blur,
    if (tint) 'tint': true,
  };

  static LookBackground? fromJson(Object? json) {
    if (json is! Map || json['picture'] is! String) return null;
    return LookBackground(
      picture: json['picture'] as String,
      zoom: _number(json['zoom'], 1).clamp(1, maxZoom),
      dx: _number(json['dx'], 0).clamp(-1, 1),
      dy: _number(json['dy'], 0).clamp(-1, 1),
      fade: _number(json['fade'], .28).clamp(0, maxFade),
      blur: _number(json['blur'], 0).clamp(0, 1),
      tint: json['tint'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LookBackground &&
      other.picture == picture &&
      other.zoom == zoom &&
      other.dx == dx &&
      other.dy == dy &&
      other.fade == fade &&
      other.blur == blur &&
      other.tint == tint;

  @override
  int get hashCode => Object.hash(picture, zoom, dx, dy, fade, blur, tint);
}

/// What one form of a player holds and, in [LookLayout.free], where.
@immutable
class LookPage {
  const LookPage({
    required this.parts,
    this.items = const {},
    this.ring,
    this.order = const [],
    this.stickers = const [],
  });

  final Set<LookPart> parts;

  /// By [LookSlot]; a part without a place stands where it starts.
  final Map<String, LookItem> items;

  /// Where a timeline around the cover was moved to: its way from the
  /// cover's middle and its width in shares of the cover's. Null while it
  /// follows the cover.
  final LookItem? ring;

  /// What lies over what, from the bottom.
  final List<String> order;
  final List<LookSticker> stickers;

  LookPage copyWith({
    Set<LookPart>? parts,
    Map<String, LookItem>? items,
    LookItem? Function()? ring,
    List<String>? order,
    List<LookSticker>? stickers,
  }) => LookPage(
    parts: parts ?? this.parts,
    items: items ?? this.items,
    ring: ring == null ? this.ring : ring(),
    order: order ?? this.order,
    stickers: stickers ?? this.stickers,
  );

  Map<String, Object> toJson() => {
    'parts': [for (final part in parts) part.name],
    if (items.isNotEmpty)
      'items': {
        for (final MapEntry(:key, :value) in items.entries) key: value.toJson(),
      },
    'ring': ?ring?.toJson(),
    if (order.isNotEmpty) 'order': order,
    if (stickers.isNotEmpty)
      'stickers': [for (final sticker in stickers) sticker.toJson()],
  };

  /// The most stickers read back.
  static const mostStickers = 80;

  static LookPage? fromJson(Object? json, LookForm form, {required bool lock}) {
    if (json is! Map || json['parts'] is! List) return null;
    final names = (json['parts'] as List).toSet();
    final items = json['items'];
    final order = json['order'];
    final stickers = json['stickers'];
    final taken = {...LookSlot.all, 'bg'};
    return LookPage(
      parts: {
        for (final part in LookPart.values)
          if (names.contains(part.name) && part.isFor(form, lock: lock)) part,
      },
      items: {
        if (items is Map)
          for (final slot in LookSlot.all)
            slot: ?LookItem.fromJson(items[slot]),
      },
      ring: LookItem.fromJson(json['ring']),
      order: [if (order is List) ...order.whereType<String>()],
      stickers: [
        if (stickers is List)
          for (final json in stickers.take(mostStickers))
            if (LookSticker.fromJson(json) case final sticker?
                when taken.add(sticker.id))
              sticker,
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LookPage &&
      setEquals(other.parts, parts) &&
      mapEquals(other.items, items) &&
      other.ring == ring &&
      listEquals(other.order, order) &&
      listEquals(other.stickers, stickers);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(parts),
    Object.hashAllUnordered(items.values),
    ring,
    Object.hashAll(order),
    Object.hashAll(stickers),
  );
}

/// One player: what it is put together from. [ready] ones come with the app
/// and never change; changing one makes a copy.
@immutable
class PlayerLook {
  const PlayerLook({
    required this.id,
    required this.pages,
    this.base,
    this.number = 1,
    this.name,
    this.by,
    this.layout = LookLayout.classic,
    this.art = LookArt.cover,
    this.finishes = const {},
    this.title = LookTitle.plain,
    this.line = LookLine.wave,
    this.path = LookPath.line,
    this.buttons = LookButtons.soft,
    this.color = LookColor.cover,
    this.leftHand = false,
    this.background,
    this.picture,
    this.clock,
  });

  final String id;

  /// The ready player a copy was made from, or [blankId]; null for a ready
  /// one.
  final String? base;

  /// Counts the copies of one [base].
  final int number;

  /// What the people who made it call it; null while it goes by its [base].
  final String? name;

  /// Who made one that came from a file, empty where the file does not say.
  /// Null for one made here.
  final String? by;

  /// The most letters of [name] and [by].
  static const mostName = 40;

  final LookLayout layout;
  final LookArt art;

  /// By [LookArt.finishOf]; without one the first of [LookFinish.of] holds.
  final Map<LookArt, LookFinish> finishes;
  final LookTitle title;
  final LookLine line;
  final LookPath path;
  final LookButtons buttons;
  final LookColor color;

  /// [LookLayout.side] with its controls on the left.
  final bool leftHand;
  final LookBackground? background;

  /// A picture in place of every song's cover.
  final String? picture;

  /// The time and the day of a lock screen, which is made like a player.
  /// Null for a player.
  final LookClock? clock;
  final Map<LookForm, LookPage> pages;

  static const classicId = 'classic';

  /// The empty page that people start one of their own from.
  static const blankId = 'blank';

  bool get ready => base == null;

  /// The player as the app always had it, drawn by its own page.
  bool get isClassic => id == classicId;

  /// Whether it is the empty page, or was started from it.
  bool get fromBlank => (base ?? id) == blankId;

  bool get isLock => clock != null;

  LookPage page(LookForm form) =>
      pages[form] ??
      LookPage(parts: isLock ? baseLockParts(form) : baseParts(form));

  LookFinish finish(LookArt art) =>
      finishes[art.finishOf] ?? LookFinish.of(art).first;

  bool has(LookForm form, LookPart part) => page(form).parts.contains(part);

  /// Every picture it shows.
  Set<String> get pictures => {
    ?background?.picture,
    ?picture,
    for (final page in pages.values)
      for (final sticker in page.stickers) ?sticker.picture,
  };

  /// The parts a player has before any is added or taken away.
  static Set<LookPart> baseParts(LookForm form) => {
    LookPart.cover,
    LookPart.title,
    LookPart.timeline,
    LookPart.lyrics,
    if (form != LookForm.phone) LookPart.upNext,
    LookPart.shuffle,
    LookPart.repeat,
    if (form != LookForm.computer) LookPart.devices,
    if (form == LookForm.computer) ...const [
      LookPart.speed,
      LookPart.gain,
      LookPart.volume,
      LookPart.nextSong,
    ],
    LookPart.quality,
  };

  /// As [baseParts] for a lock screen. A computer left alone has no buttons:
  /// the first touch closes the page.
  static Set<LookPart> baseLockParts(LookForm form) => {
    LookPart.clock,
    LookPart.date,
    LookPart.cover,
    LookPart.title,
    LookPart.timeline,
    if (form != LookForm.computer) ...const [
      LookPart.controls,
      LookPart.lyrics,
      LookPart.favorite,
      LookPart.lock,
    ],
  };

  PlayerLook copyWith({
    String? id,
    String? base,
    int? number,
    String? Function()? name,
    String? Function()? by,
    LookLayout? layout,
    LookArt? art,
    Map<LookArt, LookFinish>? finishes,
    LookTitle? title,
    LookLine? line,
    LookPath? path,
    LookButtons? buttons,
    LookColor? color,
    bool? leftHand,
    LookBackground? Function()? background,
    String? Function()? picture,
    LookClock? clock,
    Map<LookForm, LookPage>? pages,
  }) => PlayerLook(
    id: id ?? this.id,
    base: base ?? this.base,
    number: number ?? this.number,
    name: name == null ? this.name : name(),
    by: by == null ? this.by : by(),
    layout: layout ?? this.layout,
    art: art ?? this.art,
    finishes: finishes ?? this.finishes,
    title: title ?? this.title,
    line: line ?? this.line,
    path: path ?? this.path,
    buttons: buttons ?? this.buttons,
    color: color ?? this.color,
    leftHand: leftHand ?? this.leftHand,
    background: background == null ? this.background : background(),
    picture: picture == null ? this.picture : picture(),
    clock: clock ?? this.clock,
    pages: pages ?? this.pages,
  );

  PlayerLook withPage(LookForm form, LookPage page) =>
      copyWith(pages: {...pages, form: page});

  PlayerLook withFinish(LookFinish finish) =>
      copyWith(finishes: {...finishes, finish.art: finish});

  Map<String, Object> toJson() => {
    'id': id,
    'base': ?base,
    'number': number,
    'name': ?name,
    'by': ?by,
    'layout': layout.name,
    'art': art.name,
    if (finishes.isNotEmpty)
      'finishes': [for (final finish in finishes.values) finish.name],
    'title': title.name,
    'line': line.name,
    if (path != LookPath.line) 'path': path.name,
    'buttons': buttons.name,
    'color': color.name,
    if (leftHand) 'leftHand': true,
    'background': ?background?.toJson(),
    'picture': ?picture,
    'clock': ?clock?.toJson(),
    'pages': {
      for (final MapEntry(:key, :value) in pages.entries)
        key.name: value.toJson(),
    },
  };

  static PlayerLook? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final base = json['base'];
    if (id is! String || base is! String) return null;
    final finishes = json['finishes'];
    final pages = json['pages'];
    final picture = json['picture'];
    final clock = LookClock.fromJson(json['clock']);
    return PlayerLook(
      id: id,
      base: base,
      number: _number(json['number'], 1).round(),
      name: _words(json['name'], mostName),
      by: _words(json['by'], mostName),
      layout: clock != null
          ? LookLayout.free
          : _named(LookLayout.values, json['layout'], LookLayout.classic),
      art: _named(LookArt.values, json['art'], LookArt.cover),
      finishes: {
        if (finishes is List)
          for (final finish in LookFinish.values)
            if (finishes.contains(finish.name)) finish.art: finish,
      },
      title: _named(LookTitle.values, json['title'], LookTitle.plain),
      line: _named(LookLine.values, json['line'], LookLine.wave),
      path: _named(LookPath.values, json['path'], LookPath.line),
      buttons: _named(LookButtons.values, json['buttons'], LookButtons.soft),
      color: _named(LookColor.values, json['color'], LookColor.cover),
      leftHand: json['leftHand'] == true,
      background: LookBackground.fromJson(json['background']),
      picture: picture is String ? picture : null,
      clock: clock,
      pages: {
        if (pages is Map)
          for (final form in LookForm.values)
            form: ?LookPage.fromJson(
              pages[form.name],
              form,
              lock: clock != null,
            ),
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerLook &&
      other.id == id &&
      other.base == base &&
      other.number == number &&
      other.name == name &&
      other.by == by &&
      other.layout == layout &&
      other.art == art &&
      mapEquals(other.finishes, finishes) &&
      other.title == title &&
      other.line == line &&
      other.path == path &&
      other.buttons == buttons &&
      other.color == color &&
      other.leftHand == leftHand &&
      other.background == background &&
      other.picture == picture &&
      other.clock == clock &&
      mapEquals(other.pages, pages);

  @override
  int get hashCode => Object.hash(
    id,
    base,
    number,
    name,
    by,
    layout,
    art,
    title,
    line,
    path,
    buttons,
    color,
    leftHand,
    background,
    picture,
    clock,
  );
}
