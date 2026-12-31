import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/picture_look.dart';
import 'package:mornye/screens/settings/places/pictures/small_app.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/utils/look_curve.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/widgets/player_look/look_art_painters.dart';
import 'package:mornye/widgets/player_look/look_clock.dart';
import 'package:mornye/widgets/player_look/look_clock_painters.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';
import 'package:mornye/widgets/player_look/look_curve_painter.dart';
import 'package:mornye/widgets/player_look/look_ground.dart';
import 'package:mornye/widgets/player_look/look_panel.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_shade.dart';
import 'package:mornye/widgets/player_look/look_sticker.dart';
import 'package:mornye/widgets/player_look/look_timeline.dart';
import 'package:mornye/widgets/player_look/look_title.dart';
import 'package:mornye/widgets/player_look/look_words.dart';

/// Where the small song is.
const _place = AlwaysStoppedAnimation(.4);
const _none = AlwaysStoppedAnimation(0.0);
const _whole = AlwaysStoppedAnimation(1.0);
const _heard = '1:24';
const _length = '3:30';

/// What a lock screen's clock says here.
const _time = [LookDigit('0'), LookDigit('8'), LookDigit('2'), LookDigit('6')];

/// The players and lock screens people put together, in small: their own
/// layout, drawn by the painters of the player itself.
class OwnPlayerPicture {
  OwnPlayerPicture(this.kit);

  final PictureCanvas kit;
  final _scenes = <PlayerLook, _Scene>{};

  /// Draws [look] on the small app in [box], on the page of [form] or the one
  /// the small app has.
  void paint(PlayerLook look, Rect box, double strength, {LookForm? form}) {
    form ??= kit.look.computer ? LookForm.computer : LookForm.phone;
    var scene = _scenes[look];
    if (scene == null || !scene.isOf(kit, box, form)) {
      _scenes.remove(look)?.dispose();
      // Only the one before it is still needed, while it leaves.
      while (_scenes.length > 1) {
        _scenes.remove(_scenes.keys.first)!.dispose();
      }
      scene = _scenes[look] = _Scene(kit, look, box, form);
    }
    kit.faded(strength, () => scene!.paint(box));
  }

  void clear() {
    for (final scene in _scenes.values) {
      scene.dispose();
    }
    _scenes.clear();
  }
}

/// What turns with the music: a label, or the print of a disc.
typedef _Turning = ({Offset middle, double radius, bool ring});

/// One player as it is set now. What stands still is kept as two images,
/// below the turning cover and above it.
class _Scene {
  _Scene(this.kit, this.look, Rect box, this.form)
    : _facts = kit.facts,
      _dress = kit.look,
      _aspect = box.size.aspectRatio {
    window = Size(form.width, form.width / _aspect);
    final background = _peek(look.background?.picture);
    final picture =
        background ??
        (look.color == LookColor.picture ? _peek(look.picture) : null);
    colors = lookScheme(
      look.color,
      cover: kit.scheme,
      app: kit.scheme,
      picture: picture?.color,
      dark: lookPageDark(look, background),
      behind: background != null,
    );
    page = look.page(form);
    dye = LookDye.of(_peek(look.picture)?.color ?? kit.scheme.primary);
    switch (look.layout) {
      case LookLayout.panel:
        _asPanel();
      case LookLayout.queue:
        _asQueue();
      default:
        _asPage();
    }
  }

  final PictureCanvas kit;
  final PlayerLook look;
  final LookForm form;
  final double _aspect;
  final PictureFacts _facts;
  final PictureLook _dress;

  /// The page it is laid out on, as large as its form's.
  late final Size window;
  late final ColorScheme colors;
  late final LookPage page;
  late final LookDye dye;

  /// Where its parts are, each group on a page of its own.
  late final Map<String, LookItem> _items;
  late final List<String> _order;
  late final LookArt _art;
  late final Offset _origin;
  late final double _scale;
  late final LookLayoutResult? _layout;

  /// The colors of the parts, which stand on a card in the queue.
  late final ColorScheme _ink;
  late final VoidCallback _ground;

  _Turning? _turning;
  LookCurve? _curve;
  final _glyphs = LookGlyphs();
  ui.Image? _below;
  ui.Image? _above;

  static LookPicture? _peek(String? id) =>
      id == null ? null : LookPictures.instance.peek(id);

  bool isOf(PictureCanvas kit, Rect box, LookForm form) =>
      form == this.form &&
      identical(_facts, kit.facts) &&
      _dress == kit.look &&
      (_aspect - box.size.aspectRatio).abs() < .01;

  void dispose() {
    _below?.dispose();
    _above?.dispose();
    _glyphs.clear();
  }

  // ---- the three kinds of pages

  void _use(
    LookLayoutResult layout,
    LookArt art, {
    Offset origin = Offset.zero,
    double scale = 1,
  }) {
    _layout = layout;
    _put(layout.items, layout.order, art, origin, scale);
  }

  void _put(
    Map<String, LookItem> items,
    List<String> order,
    LookArt art,
    Offset origin,
    double scale,
  ) {
    _items = {
      for (final MapEntry(:key, :value) in items.entries)
        key: value.h == 0 && key == LookSlot.cover
            ? value.copyWith(h: value.w * art.tall)
            : value,
    };
    _order = order;
    _art = art;
    _origin = origin;
    _scale = scale;
  }

  void _asPage() {
    final stage = LookStage.fit(
      form,
      window,
      top: LookStage.headerOf(form, lock: look.isLock) * .6,
      lock: look.isLock,
    );
    final layout = layOutLook(
      look,
      stage,
      titleHeight: _titleHeight,
      lyrics: true,
      upcoming: 4,
    );
    _use(layout, look.art, origin: stage.origin, scale: stage.scale);
    _ink = colors;
    if (_items[LookSlot.line] case final line? when layout.curved) {
      final shift = stage.origin / stage.scale;
      _curve = lookCurve(
        look,
        look.art,
        line,
        rtl: kit.isRtl,
        room: Rect.fromLTRB(
          16 - shift.dx,
          LookStage.headerOf(form, lock: look.isLock) - 6,
          window.width / stage.scale - shift.dx - 16,
          window.height / stage.scale - shift.dy - 12,
        ),
      );
    }
    _ground = () => _fill(Offset.zero & window, colors.surface, _origin);
  }

  void _asPanel() {
    final phone = form == LookForm.phone;
    final width = phone ? window.width : LookPanel.width;
    final top = phone ? 0.0 : 52.0;
    final (:layout, :height) = layOutPanel(
      look,
      form,
      width: width,
      room: phone ? null : window.height - top - LookPanel.room,
      titleHeight: _titleHeight,
      lyrics: false,
      upcoming: 4,
    );
    final tall = phone ? height + 24 : height;
    final at = phone
        ? Rect.fromLTWH(0, window.height - tall, width, tall)
        : Rect.fromLTWH(
            window.width - width - LookPanel.room,
            top,
            width,
            window.height - top - LookPanel.room,
          );
    _use(layout, lookArtShown(look, lyrics: false), origin: at.topLeft);
    _ink = colors;
    _ground = () {
      _library(phone, phone ? window.width : at.left);
      final corner = Radius.circular(28);
      kit.clipped(
        RRect.fromRectAndCorners(
          at,
          topLeft: corner,
          topRight: corner,
          bottomLeft: phone ? Radius.zero : corner,
          bottomRight: phone ? Radius.zero : corner,
        ),
        () => _fill(at, colors.surfaceContainerLow, at.topLeft),
      );
    };
  }

  /// The app a docked player stands on.
  void _library(bool phone, double width) {
    final scheme = kit.scheme;
    final margin = phone ? 20.0 : 48.0;
    final across = phone ? 2 : 4;
    const gap = 18.0;
    final side = (width - margin * 2 - gap * (across - 1)) / across;
    kit
      ..box(0, 0, window.width, window.height, 0, scheme.surface)
      ..text(
        _facts.words.library,
        margin,
        phone ? 96 : 84,
        phone ? 38 : 40,
        720,
        scheme.onSurface,
      );
    for (var i = 0; i < across * 4; i++) {
      kit.cover(
        SmallApp.shelf(i),
        margin + side / 2 + (side + gap) * (i % across),
        (phone ? 124 : 116) + side / 2 + (side + gap) * (i ~/ across),
        side / 2,
        corner: 20,
      );
    }
  }

  void _asQueue() {
    final phone = form == LookForm.phone;
    final margin = phone ? 12.0 : 40.0;
    final width = window.width - margin * 2;
    final parts = {...page.parts}..remove(LookPart.upNext);
    final row = lookRowHeight(1) + (phone ? 4 : 8);
    final top = phone ? 40.0 : 64.0;
    final height = lookQueueHeight(form, parts, 1);
    final card = Rect.fromLTWH(margin, top + (row + 3) * 2, width, height);
    final art = lookArtShown(look, lyrics: false);
    _layout = null;
    _put(
      layOutQueueSong(look, form, width: width, titleHeight: _titleHeight),
      LookSlot.all,
      art,
      card.topLeft,
      1,
    );
    final ground = colors.primaryContainer;
    final text = colors.onPrimaryContainer;
    Color mix(double share) => Color.lerp(ground, text, share)!;
    _ink = colors.copyWith(
      surface: ground,
      onSurface: text,
      onSurfaceVariant: mix(.78),
      secondaryContainer: mix(.22),
      onSecondaryContainer: text,
      surfaceContainer: mix(.13),
    );
    _ground = () {
      _fill(Offset.zero & window, colors.surface, Offset.zero);
      for (var i = 0; i < 2; i++) {
        _song(
          Rect.fromLTWH(margin, top + (row + 3) * i, width, row),
          i + 1,
          colors.surfaceContainerLow,
          first: i == 0,
        );
      }
      kit.box(card.left, card.top, card.width, card.height, 6, ground);
      var y = card.bottom + 3;
      for (var i = 2; y < window.height; i++, y += row + 3) {
        _song(
          Rect.fromLTWH(margin, y, width, row),
          i + 1,
          colors.surfaceContainerLow,
        );
      }
    };
  }

  /// The page's color, and the picture people put behind it.
  void _fill(Rect at, Color color, Offset origin) {
    kit.box(at.left, at.top, at.width, at.height, 0, color);
    final background = look.background;
    final picture = _peek(background?.picture);
    if (background == null || picture == null) return;
    final bare = [
      LookSlot.title,
      LookSlot.lyric,
      LookSlot.volume,
      if (_curve == null) LookSlot.line,
      if (look.buttons == LookButtons.plain) ...[
        LookSlot.buttons,
        LookSlot.parts,
      ],
    ];
    kit.canvas
      ..save()
      ..translate(at.left, at.top);
    paintLookGround(
      kit.canvas,
      at.size,
      picture,
      background,
      colors,
      texts: [
        if (look.layout != LookLayout.queue)
          for (final slot in bare)
            if (switch (_items[slot]) {
                  final item? when slot == LookSlot.line =>
                    LookTimeline.withTimes(item, 1),
                  final item => item,
                }
                case final item?)
              Rect.fromLTWH(
                item.left * _scale + origin.dx - at.left,
                item.top * _scale + origin.dy - at.top,
                item.w * _scale,
                item.h * _scale,
              ),
      ],
    );
    kit.canvas.restore();
  }

  // ---- drawing

  void paint(Rect box) {
    final canvas = kit.canvas;
    if (_below == null) _keep(box);
    canvas
      ..save()
      ..translate(box.left, box.top)
      ..scale(box.width / window.width);
    final whole = Offset.zero & window;
    if (_below case final below?) {
      kit.image(below, whole, quality: FilterQuality.medium);
      _turn();
      if (_above case final above?) {
        kit.image(above, whole, quality: FilterQuality.medium);
      }
    } else {
      _drawBelow();
      _turn();
      _drawAbove();
    }
    _onPage(_line);
    canvas.restore();
  }

  void _keep(Rect box) {
    // As large as it gets while its tile opens.
    final width =
        (math.max(box.width, form == LookForm.phone ? 204 : 380) *
                math.min(_dress.pixelRatio, 3))
            .ceil();
    final height = (width / _aspect).ceil();
    ui.Image? still(VoidCallback draw) => kit.still(width, height, () {
      kit.canvas.scale(width / window.width);
      draw();
    });
    _below = still(_drawBelow);
    if (_below != null) _above = still(_drawAbove);
  }

  /// Draws on the page of the parts.
  void _onPage(VoidCallback draw) =>
      kit.placed(_origin.dx, _origin.dy, draw, scale: _scale);

  void _drawBelow() {
    _ground();
    _onPage(() {
      if (_layout?.rail case final rail?) {
        kit.box(
          rail.left,
          rail.top,
          rail.width,
          rail.height,
          rail.width / 2,
          colors.surfaceContainer,
        );
      }
      for (final slot in _order) {
        if (slot == LookSlot.cover) {
          _in(slot, (size) => _cover(size, over: false));
          if (_turning != null) return;
        } else {
          _part(slot);
        }
        _shadesOn(slot);
      }
    });
  }

  /// What lies over a cover that turns.
  void _drawAbove() => _onPage(() {
    if (_turning == null) return;
    _in(LookSlot.cover, (size) => _cover(size, over: true));
    _shadesOn(LookSlot.cover);
    for (final slot in _order.skip(_order.indexOf(LookSlot.cover) + 1)) {
      _part(slot);
      _shadesOn(slot);
    }
  });

  /// Draws a part in its own box, turned as it is.
  void _in(String slot, void Function(Size size) draw) {
    final item = _items[slot];
    if (item == null) return;
    kit.canvas
      ..save()
      ..translate(item.cx, item.cy)
      ..rotate(item.turn)
      ..translate(-item.w / 2, -item.h / 2);
    draw(Size(item.w, item.h));
    kit.canvas.restore();
  }

  /// The page's color behind the text that lies on [picture].
  void _shadesOn(String picture) {
    final layout = _layout;
    if (layout == null) return;
    for (final slot in LookSlot.flat) {
      final on = lookShadeOn(
        look,
        slot,
        items: _items,
        layout: layout,
        art: _art,
        stickers: page.stickers,
      );
      if (on != picture) continue;
      _in(
        slot,
        (size) => LookShadePainter.shade(
          kit.canvas,
          Offset.zero & size,
          colors.surface,
          lookShadeStrength,
        ),
      );
    }
  }

  void _part(String slot) {
    final item = _items[slot];
    if (item == null) return;
    if (page.stickers.where((sticker) => sticker.id == slot).firstOrNull
        case final sticker?) {
      kit.placed(
        item.cx,
        item.cy,
        turn: item.turn,
        () => paintLookSticker(
          kit.canvas,
          item.w,
          sticker,
          letters: (size) => _letters(size, height: 1, color: colors.onSurface),
          dye: LookDye.of(kit.scheme.primary),
          ground: colors.secondaryContainer,
        ),
      );
      return;
    }
    _in(
      slot,
      (size) => switch (slot) {
        LookSlot.clock => _clock(size),
        LookSlot.date => _date(item),
        LookSlot.lock => kit.glyph(
          Icons.lock_outline,
          size.width / 2,
          size.height / 2,
          23,
          _ink.onSurfaceVariant,
        ),
        LookSlot.title => _title(item),
        LookSlot.line => _times(size),
        LookSlot.buttons => _buttons(size),
        LookSlot.parts => _tools(size),
        LookSlot.volume => _volume(size),
        LookSlot.lyric => _lyric(size),
        _ => _next(size),
      },
    );
  }

  // ---- the cover

  /// The song's cover or the picture people put in its place, in a square of
  /// [side] around the origin.
  void _picture(double side, {double corner = 0}) {
    if (look.picture == null) {
      kit.cover(SmallApp.song, 0, 0, side / 2, corner: corner);
      return;
    }
    final box = Rect.fromCenter(center: Offset.zero, width: side, height: side);
    final picture = _peek(look.picture);
    kit.clipped(RRect.fromRectAndRadius(box, Radius.circular(corner)), () {
      if (picture == null) {
        kit.canvas.drawRect(box, kit.fillPaint(colors.surfaceContainerHighest));
        return;
      }
      final own = Size(
        picture.image.width.toDouble(),
        picture.image.height.toDouble(),
      );
      if (picture.cutOut) {
        kit.canvas.drawRect(
          box,
          kit.fillPaint(oklch(.86, .05, LookDye.of(picture.color).hue)),
        );
        final fitted = applyBoxFit(BoxFit.contain, own, box.size * .84);
        kit.image(
          picture.image,
          Rect.fromCenter(
            center: Offset.zero,
            width: fitted.destination.width,
            height: fitted.destination.height,
          ),
          quality: FilterQuality.medium,
        );
        return;
      }
      final scale = side / own.shortestSide;
      kit.image(
        picture.image,
        Rect.fromCenter(
          center: Offset.zero,
          width: own.width * scale,
          height: own.height * scale,
        ),
        quality: FilterQuality.medium,
      );
    });
  }

  /// A record or a CD at [middle]; its label turns.
  void _disc(
    Offset middle,
    double side,
    double label, {
    required bool over,
    bool cd = false,
  }) {
    final finish = look.finish(cd ? LookArt.cd : LookArt.disc);
    final silver = finish == LookFinish.silver;
    CustomPainter painter({required bool over}) => cd
        ? LookCdPainter(
            silver: silver,
            dark: colors.brightness == Brightness.dark,
            over: over,
          )
        : LookVinylPainter(
            finish: finish,
            dye: dye,
            page: _ink.surface,
            label: label,
            over: over,
          );
    final size = Size.square(side);
    kit.placed(middle.dx - side / 2, middle.dy - side / 2, () {
      painter(over: over).paint(kit.canvas, size);
      // Nothing is printed on a silver one, so nothing on it turns.
      if (silver) painter(over: true).paint(kit.canvas, size);
    });
    if (over || silver) return;
    _turning = (
      middle: middle,
      radius: cd
          ? side / 2
          : (finish == LookFinish.picture ? side * .994 : side * label) / 2,
      ring: cd,
    );
  }

  void _turn() {
    final turning = _turning;
    if (turning == null) return;
    _onPage(
      () => _in(
        LookSlot.cover,
        (_) => kit.placed(turning.middle.dx, turning.middle.dy, () {
          final radius = turning.radius;
          final box = Rect.fromCircle(center: Offset.zero, radius: radius);
          kit.canvas.clipPath(
            turning.ring
                ? const LookCdClipper()
                      .getClip(box.size)
                      .shift(Offset(-radius, -radius))
                : (Path()..addOval(box)),
          );
          kit.canvas.rotate(kit.soundTime * fullTurn / 5.2 % fullTurn);
          _picture(radius * 2);
        }),
      ),
    );
  }

  void _cover(Size size, {required bool over}) {
    final side = size.width;
    final canvas = kit.canvas;
    final middle = size.center(Offset.zero);
    switch (_art) {
      case LookArt.disc:
        _disc(middle, side * .98, .36, over: over);
      case LookArt.cd:
        _disc(middle, side * .98, 1, over: over, cd: true);
      case LookArt.deck:
        final disc = side * LookArm.radius * 2;
        _disc(Offset(disc / 2, side - disc / 2), disc, .36, over: over);
        if (!over) return;
        LookArmPainter(
          place: _place,
          on: _whole,
          accent: _ink.primary,
        ).paint(canvas, Size.square(side));
      case LookArt.record:
        final sleeve = side * .8;
        final disc = sleeve * .955;
        _disc(Offset(side - disc / 2, sleeve / 2), disc, .345, over: over);
        if (!over) return;
        final box = Offset.zero & Size.square(sleeve);
        lookShadow(
          canvas,
          Path()..addRect(box),
          blur: side * .035,
          drop: side * .01,
          alpha: .3,
        );
        kit.placed(
          sleeve / 2,
          sleeve / 2,
          () => _picture(sleeve, corner: side * .02),
        );
        const LookSleevePainter().paint(canvas, box.size);
      case LookArt.tape:
        if (look.finish(LookArt.tape) == LookFinish.tapeClear) {
          _tape(size, LookTapeLayer.backing);
        }
        _tape(size, LookTapeLayer.shell);
        const strip = LookTapePainter.strip;
        final u = side / 100;
        final box = Rect.fromLTWH(
          strip.left * u,
          strip.top * u,
          strip.width * u,
          strip.height * u,
        );
        kit.clipped(
          RRect.fromRectAndRadius(box, Radius.circular(1.6 * u)),
          () => kit.placed(
            box.center.dx,
            box.center.dy,
            () => _picture(box.width),
          ),
        );
        _tape(size, LookTapeLayer.window);
      case LookArt.words:
        _words(size);
      case LookArt.cover:
        final finish = look.finish(LookArt.cover);
        final print = finish == LookFinish.print;
        if (print) LookPaperPainter().paint(canvas, size);
        final corner = math.min(28.0, side * .14);
        kit.placed(
          middle.dx,
          middle.dy,
          () => _picture(
            print ? side * .896 : side,
            corner: switch (finish) {
              LookFinish.print => 0,
              LookFinish.sharp => math.min(3, corner),
              _ => corner,
            },
          ),
        );
    }
  }

  void _tape(Size size, LookTapeLayer layer) {
    final song = kit.songAt(SmallApp.song);
    // It leaves the canvas in its own measure.
    kit.placed(
      0,
      0,
      () => LookTapePainter(
        finish: look.finish(LookArt.tape),
        dye: dye,
        place: _place,
        turn: _none,
        title: song?.title ?? '',
        artist: song?.artist ?? '',
        length: _length,
        fontFamily: _dress.fontFamily,
        layer: layer,
      ).paint(kit.canvas, size),
    );
  }

  /// The line being sung, as large as it fits.
  void _words(Size size) {
    final text = PictureWords.lyrics.first;
    final style = LookWords.fit(
      text,
      size,
      (size) => _letters(size, height: 1.08),
    );
    final middle = look.finish(LookArt.words) == LookFinish.wordsMiddle;
    final painter = _laid(text, style, size.width, align: middle ? .5 : 0);
    painter
      ..paint(kit.canvas, Offset(0, (size.height - painter.height) / 2))
      ..dispose();
  }

  // ---- text

  /// A line of the song in [width], which starts, stands in the middle or ends
  /// there as [align] says.
  void _songText(
    double width,
    double y,
    double size,
    int weight,
    Color color,
    double align, {
    bool artist = false,
  }) {
    final song = kit.songAt(SmallApp.song);
    final words = artist ? song?.artist : song?.title;
    final wide = words == null || words.isEmpty
        ? math.min(size * (artist ? 5.4 : 7) * .86, width * (artist ? .5 : .78))
        : math.min(kit.widthOf(words, size, weight), width);
    kit.songText(
      SmallApp.song,
      (width - wide) * align,
      y,
      size,
      weight,
      color,
      artist: artist,
      maxWidth: width,
    );
  }

  /// The letters of the title.
  TextStyle _letters(double size, {double height = 1.06, Color? color}) =>
      lookTitleStyleOf(
        TextStyle(fontFamily: _dress.fontFamily),
        look.title,
        size,
        color: color ?? _ink.onSurface,
        height: height,
      );

  TextPainter _laid(
    String text,
    TextStyle style,
    double width, {
    double align = 0,
    int? lines,
  }) => TextPainter(
    text: TextSpan(text: text, style: style),
    textAlign: switch (align) {
      < .25 => TextAlign.left,
      > .75 => TextAlign.right,
      _ => TextAlign.center,
    },
    textDirection: _dress.textDirection,
    maxLines: lines,
    ellipsis: lines == null ? null : '…',
  )..layout(minWidth: width, maxWidth: width);

  ({double size, double height}) _fitted(
    double width,
    double size,
    int lines,
  ) => lookFitTitle(
    kit.songAt(SmallApp.song)?.title ?? '',
    (size) => _letters(size, color: colors.onSurface),
    width: width,
    size: size,
    lines: lines,
    direction: _dress.textDirection,
  );

  double _titleHeight(double width, double size, int lines) =>
      _fitted(width, size, lines).height + lookArtistSize(size) * 1.6;

  void _title(LookItem item) {
    final text = kit.songAt(SmallApp.song)?.title ?? '';
    final lines = _layout?.titleLines ?? 2;
    final (:size, :height) = _fitted(item.w, item.size, lines);
    if (text.isEmpty) {
      _songText(item.w, size * .92, size, 700, _ink.onSurface, item.align);
    } else {
      _laid(text, _letters(size), item.w, align: item.align, lines: lines)
        ..paint(kit.canvas, Offset.zero)
        ..dispose();
    }
    final small = lookArtistSize(item.size);
    if (_layout?.lyricInTitle ?? false) {
      _sung(item.w, height + small * .14, small, align: item.align);
      return;
    }
    _songText(
      item.w,
      height + small * 1.12,
      small,
      520,
      _ink.onSurfaceVariant,
      item.align,
      artist: true,
    );
  }

  /// The line being sung, on one line at [y].
  void _sung(double width, double y, double size, {double align = 0}) =>
      _laid(
          PictureWords.lyrics.first,
          TextStyle(
            fontFamily: _dress.fontFamily,
            fontSize: size,
            height: 1.3,
            fontWeight: FontWeight.w600,
            color: _ink.primary,
          ),
          width,
          align: align,
          lines: 1,
        )
        ..paint(kit.canvas, Offset(0, y))
        ..dispose();

  /// The line being sung, with the ones after it where there is room.
  void _lyric(Size size) {
    if (size.height < 74) {
      final letters = (size.height * .45).clamp(15.0, 22.0);
      _sung(size.width, (size.height - letters * 1.3) / 2, letters);
      return;
    }
    final letters = (size.width / 14.5).clamp(15.0, 46.0);
    var y = 0.0;
    for (final (i, line) in PictureWords.lyrics.indexed) {
      final painter = _laid(
        line,
        TextStyle(
          fontFamily: _dress.fontFamily,
          fontSize: letters,
          height: 1.22,
          fontWeight: FontWeight.w700,
          color: _ink.onSurface.withValues(alpha: i == 0 ? 1 : .44),
        ),
        size.width,
      );
      if (y + painter.height <= size.height + 1) {
        painter.paint(kit.canvas, Offset(0, y));
      }
      y += painter.height + letters * .55;
      painter.dispose();
    }
  }

  /// One of the next songs, in [box].
  void _song(Rect box, int index, Color color, {bool first = false}) {
    final cover = box.height - 16;
    final corner = Radius.circular(first ? 20 : 5);
    kit.canvas.drawRRect(
      RRect.fromRectAndCorners(
        box,
        topLeft: corner,
        topRight: corner,
        bottomLeft: const Radius.circular(5),
        bottomRight: const Radius.circular(5),
      ),
      kit.fillPaint(color),
    );
    final x = box.left + cover + 20;
    final wide = box.right - x - 24;
    kit
      ..cover(
        index,
        box.left + 8 + cover / 2,
        box.center.dy,
        cover / 2,
        corner: 8,
      )
      ..songText(
        index,
        x,
        box.center.dy - 2,
        15.5,
        600,
        colors.onSurface,
        maxWidth: wide,
      )
      ..songText(
        index,
        x,
        box.center.dy + 16,
        13,
        500,
        colors.onSurfaceVariant,
        artist: true,
        maxWidth: wide,
      );
  }

  void _next(Size size) {
    final height = lookRowHeight(1);
    for (var i = 0; i < math.min(4, lookRowsIn(size.height, 1)); i++) {
      _song(
        Rect.fromLTWH(0, i * (height + 3), size.width, height),
        i + 1,
        _ink.surfaceContainerLow,
        first: i == 0,
      );
    }
  }

  // ---- the time of a lock screen

  void _clock(Size size) {
    final clock = look.clock!;
    final dye = LookDye.of(kit.scheme.primary);
    final fills = clock.face.fills;
    final covered = fills && clock.fill == LookFill.cover;
    LookDigitsPainter digits({required bool masked}) => LookDigitsPainter(
      clock: clock,
      digits: _time,
      change: _whole,
      glyphs: _glyphs,
      strong: _ink.primary,
      ink: _ink.onSurface,
      quiet: Color.lerp(_ink.surface, _ink.primary, .3)!,
      place: clock.fill == LookFill.song ? _place : null,
      phase: _none,
      swell: _whole,
      masked: masked,
    );
    final canvas = kit.canvas;
    if (covered) {
      digits(masked: false).paintOff(canvas, size);
      _through(size, digits(masked: true));
      return;
    }
    final painter = switch (clock.face) {
      LookFace.flip => LookFlipPainter(
        card: clock.card,
        digits: _time,
        change: _whole,
        glyphs: _glyphs,
        dye: dye,
      ),
      LookFace.tubes => LookTubesPainter(
        glow: clock.glow,
        digits: _time,
        change: _whole,
        dye: dye,
      ),
      LookFace.hands => LookHandsPainter(
        dial: clock.dial,
        time: () => DateTime(2026, 1, 1, 8, 26, 36),
        glyphs: _glyphs,
        strong: _ink.primary,
        ink: _ink.onSurface,
        page: _ink.surface,
        on: lookDialOn(_items, _art),
        swings: false,
      ),
      _ => digits(masked: false),
    };
    painter.paint(canvas, size);
  }

  /// The cover seen through [digits], in the strength they are read at.
  void _through(Size size, LookDigitsPainter digits) {
    final around = size.shortestSide * .03 + 1;
    final box = (Offset.zero & size).inflate(around);
    final dark = _ink.brightness == Brightness.dark;
    final dye = LookDye.of(_ink.primary);
    final canvas = kit.canvas..saveLayer(box, Paint());
    digits.paint(canvas, size);
    canvas.saveLayer(box, Paint()..blendMode = BlendMode.srcIn);
    kit.placed(
      size.width / 2,
      size.height / 2,
      () => _picture(size.longestSide + around * 2),
    );
    canvas
      ..drawRect(
        box,
        Paint()
          ..color = dark ? dye(.56, .07) : dye(.6, .09)
          ..blendMode = dark ? BlendMode.lighten : BlendMode.darken,
      )
      ..restore()
      ..restore();
  }

  void _date(LookItem item) {
    final locale = _facts.words.locale;
    final now = DateTime.now();
    try {
      if (look.clock!.date == LookDate.sheet) {
        final wide = item.size * LookClock.sheetWide;
        kit.placed(
          (item.w - wide) * item.align,
          0,
          () => LookDateView.sheetOf(
            locale,
            now,
            _glyphs,
            LookDye.of(kit.scheme.primary),
          ).paint(kit.canvas, Size(wide, wide * LookClock.sheetTall)),
        );
        return;
      }
      final style = TextStyle(
        fontFamily: _dress.fontFamily,
        fontSize: item.size,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: _ink.primary,
      );
      final words = LookDateView.wordsOf(
        look.clock!.date,
        locale,
        now,
        style,
        item.w,
      );
      _laid(words, style, item.w, align: item.align, lines: 1)
        ..paint(kit.canvas, Offset.zero)
        ..dispose();
    } catch (_) {
      // Dates of this language are not loaded: the page does without.
    }
  }

  // ---- the timeline

  bool _isLarge(Size size) => size.shortestSide > LookTimeline.large;

  /// The song's times, which do not move here.
  void _times(Size size) {
    if (_layout?.timeInTitle ?? false) return;
    void time(
      String text,
      Offset at,
      double size,
      Color color, {
      double by = 0,
    }) {
      final wide = kit.widthOf(text, size, 600);
      kit.text(text, at.dx - wide * by, at.dy, size, 600, color);
    }

    final quiet = _ink.onSurfaceVariant;
    if (_curve case final curve?) {
      final item = _items[LookSlot.line]!;
      for (final end in const [false, true]) {
        final at = curve.timeAt(end: end);
        kit.placed(
          size.width / 2 + at.dx,
          size.height / 2 + at.dy,
          turn: -item.turn,
          () => time(
            end ? _length : _heard,
            const Offset(0, 4.6),
            13,
            quiet,
            by: .5,
          ),
        );
      }
      return;
    }
    final Size(width: w, height: h) = size;
    final large = _isLarge(size);
    if (h > w) {
      time(
        _heard,
        Offset(w / 2, h + (large ? 24 : 18)),
        large ? 17 : 13,
        large ? _ink.onSurface : quiet,
        by: .5,
      );
      return;
    }
    if (!large) {
      final y = h / 2 + 34;
      time(_heard, Offset(0, y), 13, quiet);
      time(_length, Offset(w, y), 13, quiet, by: 1);
      return;
    }
    // Those of a bar are written on it, after the line.
    if (look.line == LookLine.bar) return;
    final letters = (h * .3).clamp(19.0, 36.0) * .86;
    time(_heard, Offset(8, h - letters * .3), letters, _ink.onSurface);
    time(_length, Offset(w - 8, h - letters * .3), letters, quiet, by: 1);
  }

  /// The line itself, whose wave moves on.
  void _line() {
    final item = _items[LookSlot.line];
    if (item == null) return;
    final strong = kit.wordInk(_ink.primary);
    final quiet = kit.wordInk(_ink.secondaryContainer);
    final phase = AlwaysStoppedAnimation(kit.now / .77 % 1);
    const song = 7;
    _in(LookSlot.line, (size) {
      final canvas = kit.canvas;
      if (_curve case final curve?) {
        LookCurvePainter(
          line: look.line,
          curve: curve,
          place: _place,
          hold: _none,
          swell: _whole,
          song: song,
          strong: strong,
          quiet: quiet,
          phase: phase,
        ).paint(canvas, size);
        return;
      }
      final Size(width: w, height: h) = size;
      final large = _isLarge(size);
      final standing = h > w;
      final bar = large && look.line == LookLine.bar;
      final thick = !large ? 44.0 : size.shortestSide * (bar ? 1 : .55);
      final inset = large && !bar && !standing ? 8.0 : 0.0;
      final box = standing
          ? Rect.fromLTWH((w - thick) / 2, 0, thick, h)
          : Rect.fromLTWH(
              inset,
              (large && !bar ? h * .3 : h / 2) - thick / 2,
              w - inset * 2,
              thick,
            );
      final edge = LookLinePainter.edgeOf(look.line, large: large);
      canvas
        ..save()
        ..translate(box.left, box.top);
      LookLinePainter(
        line: look.line,
        place: _place,
        hold: _none,
        swell: _whole,
        standing: standing,
        large: large,
        edge: edge,
        room: thick,
        song: song,
        strong: strong,
        quiet: quiet,
        rtl: kit.isRtl,
        phase: phase,
      ).paint(canvas, box.size);
      canvas.restore();
      if (!bar || standing || (_layout?.timeInTitle ?? false)) return;
      final letters = math.min((h * .3).clamp(19.0, 36.0), h * .42);
      kit
        ..text(
          _heard,
          letters * .9,
          h / 2 + letters * .36,
          letters,
          700,
          _ink.onPrimary,
        )
        ..text(
          _length,
          w - letters * .9 - kit.widthOf(_length, letters, 600),
          h / 2 + letters * .36,
          letters,
          600,
          _ink.onSecondaryContainer,
        );
    });
  }

  // ---- the buttons

  void _key(
    Rect at,
    List<double> corners,
    Color? ground,
    IconData icon,
    double size,
    Color color,
  ) {
    if (ground != null) {
      kit.canvas.drawRRect(
        RRect.fromRectAndCorners(
          at,
          topLeft: Radius.circular(corners[0]),
          topRight: Radius.circular(corners[1]),
          bottomRight: Radius.circular(corners[2]),
          bottomLeft: Radius.circular(corners[3]),
        ),
        kit.fillPaint(ground),
      );
    }
    kit.glyph(icon, at.center.dx, at.center.dy, size, color);
  }

  void _buttons(Size size) {
    final keys = LookKeys(look.buttons, size);
    final plain = look.buttons == LookButtons.plain;
    for (final (i, at) in keys.rects().indexed) {
      final main = i == 1;
      _key(
        at,
        keys.corners(i, at.size, playing: true),
        plain
            ? null
            : main
            ? _ink.primary
            : _ink.secondaryContainer,
        const [Icons.skip_previous, Icons.pause, Icons.skip_next][i],
        keys.icon(i),
        plain
            ? _ink.onSurface
            : main
            ? _ink.onPrimary
            : _ink.onSecondaryContainer,
      );
    }
  }

  void _tools(Size size) {
    final bare = _layout?.bareParts ?? false;
    final style = look.buttons;
    final shown = [
      for (final part in LookPart.buttons)
        if (page.parts.contains(part) &&
            !(look.layout == LookLayout.queue && part == LookPart.upNext))
          part,
    ];
    if (shown.isEmpty) return;
    final up = size.height > size.width;
    final gap = bare
        ? 2.0
        : style == LookButtons.round
        ? 8.0
        : 3.0;
    final along = up ? size.height : size.width;
    final across = up ? size.width : size.height;
    final cell = math.min(
      up ? across * 1.05 : 96.0,
      (along - gap * (shown.length - 1)) / shown.length,
    );
    final round = math.min(across, cell) / 2;
    final inner = style == LookButtons.round || bare ? round : 8.0;
    var at = (along - cell * shown.length - gap * (shown.length - 1)) / 2;
    for (final (i, part) in shown.indexed) {
      final before = i == 0 ? round : inner;
      final after = i == shown.length - 1 ? round : inner;
      _key(
        up
            ? Rect.fromLTWH(0, at, across, cell)
            : Rect.fromLTWH(at, 0, cell, across),
        up ? [before, before, after, after] : [before, after, after, before],
        bare || style == LookButtons.plain ? null : _ink.surfaceContainer,
        LookTools.iconOf(part),
        math.min(24, cell * .5 + 4),
        _ink.onSurface,
      );
      at += cell + gap;
    }
  }

  void _volume(Size size) {
    final up = size.height > size.width;
    final length = up ? size.height : size.width;
    kit.canvas.save();
    if (up) {
      kit.canvas
        ..translate(size.width / 2, size.height)
        ..rotate(-math.pi / 2);
    } else {
      kit.canvas.translate(0, size.height / 2);
    }
    final from = 40.0;
    final to = from + (length - from - 4) * .6;
    kit
      ..glyph(
        Icons.volume_up,
        14,
        0,
        22,
        _ink.onSurfaceVariant,
        turn: up ? math.pi / 2 : 0,
      )
      ..line(
        Offset(from, 0),
        Offset(math.max(from, to - 8), 0),
        8,
        _ink.primary,
      )
      ..line(
        Offset(to + 8, 0),
        Offset(length - 4, 0),
        8,
        _ink.secondaryContainer,
      )
      ..box(to - 2, -13, 4, 26, 2, _ink.primary);
    kit.canvas.restore();
  }
}
