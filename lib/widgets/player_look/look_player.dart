import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable, setEquals;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/look_curve.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/utils/look_text.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/player_look/look_art.dart';
import 'package:mornye/widgets/player_look/look_clock.dart';
import 'package:mornye/widgets/player_look/look_clock_painters.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';
import 'package:mornye/widgets/player_look/look_ground.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_sticker.dart';
import 'package:mornye/widgets/player_look/look_timeline.dart';
import 'package:mornye/widgets/player_look/look_title.dart';
import 'package:mornye/widgets/player_look/look_words.dart';
import 'package:mornye/widgets/player_volume_control.dart';

/// Whether [picture] makes the page of [look] dark. Null where the mode of
/// the app decides: a player on a bright picture follows it, while a lock
/// screen looks the same day and night.
bool? lookPageDark(PlayerLook look, LookPicture? picture) {
  final background = look.background;
  if (background == null || picture == null) return null;
  if (picture.darkUnder(background.fade)) return true;
  return look.isLock ? false : null;
}

/// The system's bars over a page in [theme].
SystemUiOverlayStyle lookBars(ThemeData theme) {
  final icons = theme.brightness == Brightness.dark
      ? Brightness.light
      : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: theme.brightness,
    statusBarIconBrightness: icons,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarContrastEnforced: false,
  );
}

/// Gives [builder] the colors of [look], made from the cover's scheme of the
/// theme around it.
class LookThemed extends StatefulWidget {
  const LookThemed({
    super.key,
    required this.look,
    required this.app,
    required this.builder,
  });

  final PlayerLook look;

  /// The app's own scheme.
  final ColorScheme app;
  final Widget Function(BuildContext context, ColorScheme cover) builder;

  @override
  State<LookThemed> createState() => _LookThemedState();
}

class _LookThemedState extends State<LookThemed> {
  ThemeData? _base;
  ColorScheme? _scheme;
  ThemeData? _theme;
  (LookColor, ColorScheme, Color?, bool?, bool)? _colors;

  ThemeData _themeOf(ThemeData base, LookPicture? picture) {
    // Moving a part or panning a background keeps the palette. A change
    // in the light behind it can still switch the page to a different mode.
    final dark = lookPageDark(widget.look, picture);
    final behind = widget.look.background != null && picture != null;
    final colors = (
      widget.look.color,
      widget.app,
      picture?.color,
      dark,
      behind,
    );
    if (identical(base, _base) && colors == _colors) return _theme!;
    _colors = colors;
    final scheme = lookScheme(
      widget.look.color,
      cover: base.colorScheme,
      app: widget.app,
      picture: picture?.color,
      dark: dark,
      behind: behind,
    );
    if (!identical(base, _base) || scheme != _scheme) {
      _base = base;
      _scheme = scheme;
      _theme = scheme == base.colorScheme
          ? base
          : scheme.brightness == base.brightness
          ? scopedTheme(base, scheme)
          : _otherMode(base, scheme);
    }
    return _theme!;
  }

  /// A dark page in the light mode, or a light one in the dark: its icons,
  /// sheets and menus are so too.
  static ThemeData _otherMode(ThemeData base, ColorScheme scheme) {
    final family = base.textTheme.bodyMedium?.fontFamily;
    return (scheme.brightness == Brightness.dark
        ? AppTheme.dark
        : AppTheme.light)(
      dynamicScheme: scheme,
      fontFamily: family,
      useSystemFont: family == null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final look = widget.look;
    // The same widgets with and without a picture, or a drag over the page
    // would end where the player under it changes.
    return LookPictureBuilder(
      id:
          look.background?.picture ??
          (look.color == LookColor.picture ? look.picture : null),
      builder: (context, picture) => Theme(
        data: _themeOf(base, picture),
        child: Builder(
          builder: (context) => widget.builder(context, base.colorScheme),
        ),
      ),
    );
  }
}

/// The page's own buttons over a player: what leads back, and what stands at
/// the other end.
@immutable
class LookHeader {
  const LookHeader({
    required this.leading,
    this.trailing = const [],
    this.height = 56,
  });

  final Widget leading;
  final List<Widget> trailing;
  final double height;
}

/// Where everything stands, for what is drawn over a player.
@immutable
class LookFrame {
  const LookFrame({
    required this.stage,
    required this.items,
    required this.order,
    required this.shift,
    this.travelling = const {},
    this.curve,
    this.times = true,
    this.letters = 1,
  });

  final LookStage stage;

  /// Slots and sticker ids, with their full heights, on the stage's page.
  final Map<String, LookItem> items;

  /// The visible positions of parts still on their way to [items]. A touch
  /// reads this at pointer down without rebuilding the editor on every tick.
  final Map<String, LookItem> travelling;
  final List<String> order;

  /// From the stage's page to the coordinates of the drawing.
  final Offset shift;

  /// The way of a timeline around the cover.
  final LookCurve? curve;

  /// Whether the times stand under a straight timeline.
  final bool times;

  /// How much larger than usual small text is.
  final double letters;
}

/// One player, laid out to fill its box.
class LookPlayer extends StatefulWidget {
  const LookPlayer({
    super.key,
    required this.look,
    required this.form,
    required this.cover,
    this.insets = EdgeInsets.zero,
    this.header,
    this.touches = true,
    this.editing = false,
    this.held,
    this.overlay,
    this.status = 0,
  });

  final PlayerLook look;
  final LookForm form;

  /// The scheme of the song's cover. The theme around the player holds the
  /// player's own colors.
  final ColorScheme cover;
  final EdgeInsets insets;
  final LookHeader? header;

  /// Whether fingers turn discs and swipe covers.
  final bool touches;

  /// While it is put together, what a song lacks shows a sample.
  final bool editing;

  /// The part a finger moves: it follows at once.
  final String? held;
  final Widget Function(BuildContext context, LookFrame frame)? overlay;

  /// The height of the status bar over a lock screen, which lies under it.
  final double status;

  @override
  State<LookPlayer> createState() => _LookPlayerState();
}

class _LookPlayerState extends State<LookPlayer> {
  LookStage? _stage;
  Map<String, LookPartView>? _heldParts;
  Set<String> _pictures = const {};
  Listenable? _metadata;
  Listenable? _changes;

  @override
  void initState() {
    super.initState();
    if (widget.held != null) _heldParts = {};
    _loadPictures();
  }

  @override
  void didUpdateWidget(LookPlayer old) {
    super.didUpdateWidget(old);
    if (widget.held != old.held ||
        widget.form != old.form ||
        widget.editing != old.editing ||
        widget.touches != old.touches) {
      _heldParts = widget.held == null ? null : {};
    }
    if (old.look != widget.look || old.form != widget.form) {
      _loadPictures();
    }
  }

  /// Stickers only draw what was read before.
  void _loadPictures() {
    final look = widget.look;
    final pictures = <String>{
      ?look.background?.picture,
      ?look.picture,
      for (final sticker
          in look.pages[widget.form]?.stickers ?? const <LookSticker>[])
        ?sticker.picture,
    };
    if (setEquals(pictures, _pictures)) return;
    _pictures = pictures;
    _changes = null;
    for (final id in pictures) {
      unawaited(LookPictures.instance.load(id));
    }
  }

  double get _letters => LookTextScaler.of(context).letters;

  LookLayoutResult _layOut(LookStage stage) {
    final playback = LookPlayback.of(context);
    return layOutLook(
      widget.look,
      stage,
      titleHeight: (width, size, lines) => lookTitleHeight(
        context,
        playback.title,
        widget.look.title,
        width,
        size,
        lines,
      ),
      lyrics: widget.editing || playback.hasLyrics,
      upcoming: widget.editing
          ? math.max(1, playback.next.length)
          : playback.next.length,
      letters: _letters,
    );
  }

  @override
  Widget build(BuildContext context) {
    final metadata = LookPlayback.of(context).metadata;
    if (!identical(_metadata, metadata)) {
      _metadata = metadata;
      _changes = null;
    }
    return ListenableBuilder(
      // The words of a song and the pictures of a player come in later.
      listenable: _changes ??= _pictures.isEmpty
          ? metadata
          : Listenable.merge([
              metadata,
              ..._pictures.map(LookPictures.instance.changesFor),
            ]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) => _page(context, constraints.biggest),
      ),
    );
  }

  Widget _page(BuildContext context, Size window) {
    final look = widget.look;
    final playback = LookPlayback.of(context);
    final scheme = Theme.of(context).colorScheme;
    final header = widget.header;
    final top = widget.insets.top + (header?.height ?? 0);
    final stage = LookStage.fit(
      widget.form,
      window,
      top: top,
      bottom: widget.insets.bottom,
      lock: look.isLock,
    );
    final layout = _layOut(stage);
    final page = look.page(widget.form);
    final art = lookArtShown(
      look,
      lyrics: widget.editing || playback.hasLyrics,
    );
    final stickers = {for (final sticker in page.stickers) sticker.id: sticker};
    final shift = stage.origin / stage.scale;
    final items = {
      for (final MapEntry(:key, :value) in layout.items.entries)
        key: value.h != 0
            ? value
            : value.copyWith(
                h:
                    value.w *
                    (key == LookSlot.cover
                        ? art.tall
                        : lookStickerTall(context, stickers[key]!, look.title)),
              ),
    };
    final view = window / stage.scale;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    LookCurve? curveOn(LookItem item) => !layout.curved
        ? null
        : lookCurve(
            look,
            art,
            item,
            rtl: rtl,
            letters: _letters,
            // What shows of the page, without its header.
            room: Rect.fromLTRB(
              16 - shift.dx,
              math.max(
                LookStage.headerOf(widget.form, lock: look.isLock) - 6,
                widget.status / stage.scale,
              ),
              view.width - shift.dx - 16,
              view.height - shift.dy - 12,
            ),
          );
    final line = items[LookSlot.line];
    final curve = line == null ? null : curveOn(line);
    final travelling = widget.overlay == null ? null : <String, LookItem>{};
    final frame = LookFrame(
      stage: stage,
      items: items,
      travelling: travelling ?? const {},
      order: layout.order,
      shift: shift,
      curve: curve,
      times: !layout.timeInTitle,
      letters: _letters,
    );
    final jumps = _stage != null && _stage != stage;
    _stage = stage;
    final headerEnd = look.isLock
        ? widget.status / stage.scale
        : LookStage.headerOf(widget.form);
    final under = _underHeader(items, layout.order, stickers, headerEnd);
    final dye = LookDye.of(widget.cover.primary);
    final dial = switch ((items[LookSlot.clock], items[LookSlot.cover])) {
      (final clock?, final below?) when art != LookArt.words => () {
        final away = Offset(clock.cx - below.cx, clock.cy - below.cy).distance;
        final cover = away < below.h / 2;
        return (cover: cover, past: !cover || clock.w * .465 > below.h / 2);
      }(),
      _ => (cover: false, past: true),
    };

    final swipe = LookSwipe.maybeOf(context);
    Widget placed(String name) {
      final sticker = stickers[name];
      final around = name == LookSlot.line && layout.curved;
      return LookPlaced(
        key: ValueKey(name),
        item: items[name],
        onTravel: travelling == null
            ? null
            : (now) {
                if (now == null) {
                  travelling.remove(name);
                } else {
                  travelling[name] = now;
                }
              },
        shift: shift,
        jumps:
            jumps ||
            widget.held == name ||
            around && widget.held == LookSlot.cover,
        outset: around ? LookTimeline.outset : 0,
        builder: (context, item) => sticker != null
            ? IgnorePointer(
                child: LookStickerView(
                  sticker: sticker,
                  title: look.title,
                  dye: dye,
                  lifted: widget.held == name ? 1 : 0,
                ),
              )
            : _Swiped(
                offset: switch (name) {
                  LookSlot.title => swipe,
                  // One on the edge of the page would leave a gap there.
                  LookSlot.cover
                      when art != LookArt.cover ||
                          item.left > 1 &&
                              item.left + item.w < stage.page.width - 1 =>
                    swipe,
                  _ => null,
                },
                scale: stage.scale,
                child: LookPartView(
                  slot: name,
                  item: item,
                  goal: items[name],
                  look: look,
                  parts: page.parts,
                  art: art,
                  cover: widget.cover,
                  touches: widget.touches,
                  editing: widget.editing,
                  titleLines: layout.titleLines,
                  timeInTitle: layout.timeInTitle,
                  lyricInTitle: layout.lyricInTitle,
                  bareParts: layout.bareParts,
                  timeSide: item.cx > stage.page.width / 2 ? -1 : 1,
                  side: name == LookSlot.clock
                      ? _digitsSide(items, item, stage.page.width)
                      : lookSideOf(item, stage.page.width),
                  edges:
                      name == LookSlot.line &&
                      item.left < 12 &&
                      item.left + item.w > stage.page.width - 12,
                  pixels: stage.scale * MediaQuery.devicePixelRatioOf(context),
                  dial: dial,
                  curve: around ? curveOn(item) : null,
                )._duringHold(_heldParts),
              ),
        shade: _shade(name, items, layout, art, stickers),
        shadeBelow: switch (items[name]) {
          final item? => _readable(name, item, layout).h - item.h,
          null => 0,
        },
      );
    }

    final order = [...layout.order];
    // A turntable's arm reaches over the line around its record.
    if (layout.curved && art == LookArt.deck) {
      order
        ..remove(LookSlot.line)
        ..insert(order.indexOf(LookSlot.cover), LookSlot.line);
    }
    final parts = <Widget>[
      for (final name in order) ...[
        if (name == LookSlot.title)
          LookPlaced(
            key: const ValueKey('rail'),
            item: switch (layout.rail) {
              final rail? => LookItem.box(
                rail.left,
                rail.top,
                rail.width,
                rail.height,
              ),
              null => null,
            },
            shift: shift,
            jumps: jumps,
            builder: (context, item) => DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(item.w / 2),
              ),
            ),
          ),
        placed(name),
        if (name == under)
          Positioned(
            key: const ValueKey('top'),
            left: 0,
            right: 0,
            top: 0,
            height: headerEnd + shift.dy + 48,
            child: IgnorePointer(
              child: CustomPaint(painter: _TopFade(scheme.surface)),
            ),
          ),
      ],
    ];

    return _Ground(
      color: scheme.surface,
      child: LookTextScale(
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              LookGround(
                background: look.background,
                header: header == null ? widget.status : top,
                texts: look.background == null
                    ? const []
                    : [
                        for (final name in LookSlot.flat)
                          if (_isText(name, layout) && items[name] != null)
                            _windowRect(
                              _readable(name, items[name]!, layout),
                              stage,
                            ),
                        if (curve != null)
                          for (final time in curve.times(
                            Offset(line!.cx, line.cy),
                          ))
                            _windowRect(
                              LookItem.box(
                                time.left,
                                time.top,
                                time.width,
                                time.height,
                              ),
                              stage,
                            ),
                      ],
              ),
              // Parts keep the sizes of their form's page, and the whole
              // page is scaled.
              ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: 0,
                  minHeight: 0,
                  maxWidth: double.infinity,
                  maxHeight: double.infinity,
                  child: Transform.scale(
                    scale: stage.scale,
                    alignment: Alignment.topLeft,
                    child: SizedBox.fromSize(
                      size: view,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          ...parts,
                          if (widget.overlay case final overlay?)
                            Positioned.fill(child: overlay(context, frame)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (header != null)
                Positioned(
                  left: widget.insets.left,
                  right: widget.insets.right,
                  top: widget.insets.top,
                  height: header.height,
                  child: _header(context, header, layout, page),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    LookHeader header,
    LookLayoutResult layout,
    LookPage page,
  ) {
    final count = page.parts.where((part) => part.isButton).length;
    return Row(
      children: [
        const SizedBox(width: 4),
        header.leading,
        Expanded(
          child: layout.partsInHeader && count > 0
              ? LayoutBuilder(
                  builder: (context, constraints) => Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: LookTools(
                      parts: page.parts,
                      style: widget.look.buttons,
                      bare: true,
                      size: Size(
                        math.min(constraints.maxWidth, count * 50),
                        48,
                      ),
                    ),
                  ),
                )
              : const SizedBox(),
        ),
        ...header.trailing,
        const SizedBox(width: 4),
      ],
    );
  }

  /// Whether a part is text without a ground of its own.
  bool _isText(String slot, LookLayoutResult layout) => switch (slot) {
    LookSlot.title || LookSlot.lyric || LookSlot.volume => true,
    // One around the cover has only its times to read.
    LookSlot.line => !layout.curved,
    LookSlot.buttons => widget.look.buttons == LookButtons.plain,
    LookSlot.parts =>
      widget.look.buttons == LookButtons.plain && !layout.bareParts,
    LookSlot.date => widget.look.clock?.date != LookDate.sheet,
    LookSlot.lock => true,
    // Only behind one that lies over a picture of the page.
    LookSlot.clock =>
      widget.look.background != null &&
          (widget.look.clock?.face.fills ?? false),
    _ => false,
  };

  /// The side three digits keep to: the one of the date in their column.
  double _digitsSide(Map<String, LookItem> items, LookItem at, double page) {
    final date = items[LookSlot.date];
    if (date != null && widget.look.clock!.date != LookDate.sheet) {
      final shared =
          math.min(at.left + at.w, date.left + date.w) -
          math.max(at.left, date.left);
      if (shared > math.min(at.w, date.w) * .6) return date.align;
    }
    return lookSideOf(at, page);
  }

  /// [item] with the times that stand below it.
  LookItem _readable(String slot, LookItem item, LookLayoutResult layout) =>
      slot == LookSlot.line && !layout.curved && !layout.timeInTitle
      ? LookTimeline.withTimes(item, _letters)
      : item;

  Rect _windowRect(LookItem item, LookStage stage) {
    final Offset(:dx, :dy) = stage.origin;
    return Rect.fromLTWH(
      item.left * stage.scale + dx,
      item.top * stage.scale + dy,
      item.w * stage.scale,
      item.h * stage.scale,
    );
  }

  static bool _meets(LookItem item, Rect at, {required bool round}) {
    if (round) {
      final near = Offset(
        item.cx.clamp(at.left, at.right),
        item.cy.clamp(at.top, at.bottom),
      );
      return (near - Offset(item.cx, item.cy)).distance < item.w * .49;
    }
    return Rect.fromLTWH(
      item.left,
      item.top,
      item.w,
      item.h,
    ).deflate(math.min(item.w, item.h) * .04).overlaps(at);
  }

  /// How much of the page's color a text needs behind it because it lies
  /// over the cover or a picture.
  double _shade(
    String slot,
    Map<String, LookItem> items,
    LookLayoutResult layout,
    LookArt art,
    Map<String, LookSticker> stickers,
  ) {
    final item = items[slot];
    if (item == null || slot == LookSlot.clock || !_isText(slot, layout)) {
      return 0;
    }
    var at = Rect.fromLTWH(item.left, item.top, item.w, item.h).deflate(4);
    // A line on the very edge of the cover needs nothing behind it.
    if (slot == LookSlot.line && widget.look.isLock) {
      at = item.standing
          ? Rect.fromLTRB(at.left + 14, at.top, at.right - 14, at.bottom)
          : Rect.fromLTRB(at.left, at.top + 14, at.right, at.bottom + 20);
    }
    for (final name in layout.order) {
      if (name == slot) return 0;
      final below = items[name];
      if (below == null) continue;
      final cover = name == LookSlot.cover && art != LookArt.words;
      if (!cover && stickers[name]?.picture == null) continue;
      if (_meets(below, at, round: cover && art.round)) return .86;
    }
    return 0;
  }

  /// The last cover or picture that reaches under the page's own buttons.
  String? _underHeader(
    Map<String, LookItem> items,
    List<String> order,
    Map<String, LookSticker> stickers,
    double end,
  ) {
    if (widget.header == null && widget.status == 0) return null;
    String? last;
    for (final name in order) {
      if (name != LookSlot.cover && !stickers.containsKey(name)) continue;
      final item = items[name];
      if (item != null && item.top < end - 12) last = name;
    }
    return last;
  }
}

/// One part of a player, in the size of [item].
class LookPartView extends StatelessWidget {
  const LookPartView({
    super.key,
    required this.slot,
    required this.item,
    this.goal,
    required this.look,
    required this.parts,
    required this.art,
    required this.cover,
    this.touches = true,
    this.editing = false,
    this.titleLines = 3,
    this.timeInTitle = false,
    this.lyricInTitle = false,
    this.bareParts = false,
    this.timeSide = 1,
    this.side = 0,
    this.edges = false,
    this.pixels = 1,
    this.dial = (cover: false, past: true),
    this.curve,
  });

  final String slot;
  final LookItem item;

  /// Where it glides to, if it shows.
  final LookItem? goal;
  final PlayerLook look;
  final Set<LookPart> parts;
  final LookArt art;
  final ColorScheme cover;
  final bool touches;
  final bool editing;
  final int titleLines;
  final bool timeInTitle;
  final bool lyricInTitle;
  final bool bareParts;
  final double timeSide;

  /// See [lookSideOf].
  final double side;

  /// Whether a lying timeline runs from edge to edge of the page.
  final bool edges;

  /// Pixels of the screen for one of the page.
  final double pixels;
  final LookDialOn dial;
  final LookCurve? curve;

  // LookPlaced still positions and turns each part every frame. During a
  // hold the editor only changes geometry. Reuse the contents as long as
  // their size, alignment and relation to other parts stay the same.
  LookPartView _duringHold(Map<String, LookPartView>? held) {
    if (held == null) return this;
    final last = held[slot];
    if (last != null &&
        item.w == last.item.w &&
        item.h == last.item.h &&
        item.size == last.item.size &&
        item.align == last.item.align &&
        goal?.w == last.goal?.w &&
        goal?.h == last.goal?.h &&
        goal?.size == last.goal?.size &&
        cover == last.cover &&
        art == last.art &&
        parts == last.parts &&
        look.title == last.look.title &&
        look.picture == last.look.picture &&
        look.finishes == last.look.finishes &&
        look.buttons == last.look.buttons &&
        look.line == last.look.line &&
        look.clock == last.look.clock &&
        titleLines == last.titleLines &&
        timeInTitle == last.timeInTitle &&
        lyricInTitle == last.lyricInTitle &&
        bareParts == last.bareParts &&
        pixels == last.pixels &&
        (slot != LookSlot.clock || side == last.side && dial == last.dial) &&
        (slot != LookSlot.line ||
            curve == last.curve &&
                timeSide == last.timeSide &&
                edges == last.edges)) {
      return last;
    }
    return held[slot] = this;
  }

  @override
  Widget build(BuildContext context) {
    final size = Size(item.w, item.h);
    switch (slot) {
      case LookSlot.cover:
        return _Cover(
          enabled: touches,
          swipes: !art.round && art != LookArt.deck && art != LookArt.words,
          child: LookArtView(
            look: look,
            art: art,
            cover: cover,
            touches: touches,
            radius: math.min(28, item.w * .14),
          ),
        );
      case LookSlot.title:
        return LookTitleView(
          title: look.title,
          width: item.w,
          size: item.size,
          align: item.align,
          lines: titleLines,
          time: timeInTitle,
          lyric: lyricInTitle,
        );
      case LookSlot.line:
        return LookTimeline(
          line: look.line,
          size: size,
          curve: curve,
          times: !timeInTitle,
          quality: parts.contains(LookPart.quality)
              ? const LookQuality()
              : null,
          timeSide: timeSide,
          inset: edges ? 20 : 0,
        );
      case LookSlot.buttons:
        return LookTransport(style: look.buttons, size: size);
      case LookSlot.parts:
        return LookTools(
          parts: parts,
          style: look.buttons,
          size: size,
          bare: bareParts,
        );
      case LookSlot.volume:
        return PlayerVolumeControl(upright: item.standing);
      case LookSlot.lyric:
        return LookLyricBox(
          size: size,
          sample: editing ? context.l10n.playerLookPartLyricLine : null,
          large: look.isLock,
        );
      case LookSlot.clock:
        // On its way it has the digits of where it goes: a box in between
        // would put them over each other.
        final goal = this.goal ?? item;
        final clock = look.clock!;
        final fade = AppMotion.effects(
          context,
          const AppMotionSpec(Duration(milliseconds: 180), Curves.easeOut),
        );
        return AnimatedSwitcher(
          duration: fade.duration,
          reverseDuration: fade.duration * .4,
          switchInCurve: fade.curve,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) =>
              Stack(fit: StackFit.expand, children: [...previous, ?current]),
          child: FittedBox(
            key: ValueKey(clock.face),
            child: SizedBox(
              width: goal.w,
              height: goal.h,
              child: LookClockView(
                clock: clock,
                size: Size(goal.w, goal.h),
                dye: LookDye.of(cover.primary),
                cover: (side) => LookCoverView(look: look, side: side),
                scale: pixels,
                align: side,
                on: dial,
              ),
            ),
          ),
        );
      case LookSlot.date:
        return LookDateView(
          date: look.clock!.date,
          width: goal?.w ?? item.w,
          room: goal?.size ?? item.size,
          size: item.size,
          align: item.align,
          dye: LookDye.of(cover.primary),
        );
      case LookSlot.lock:
        final scheme = Theme.of(context).colorScheme;
        return LookKey(
          icon: const AppIcon(Icons.lock_outline),
          tooltip: context.l10n.lockPlayerUnlock,
          onPressed: LookHost.of(context)?.onUnlock,
          corners: List.filled(4, size.shortestSide / 2),
          color: scheme.surface.withValues(alpha: 0),
          foreground: scheme.onSurfaceVariant,
          iconSize: 23,
        );
      default:
        return LookNextSongs(size: size);
    }
  }
}

class _TopFade extends CustomPainter {
  const _TopFade(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      lookTopFade(canvas, Offset.zero & size, color, .8);

  @override
  bool shouldRepaint(_TopFade old) => old.color != color;
}

/// The page's color, which follows the song's.
class _Ground extends StatelessWidget {
  const _Ground({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 320), Curves.easeOut),
    );
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, color, child) =>
          ColoredBox(color: color!, child: child),
      child: child,
    );
  }
}

/// A cover answers a long press and, where no disc turns under the finger, a
/// swipe to the next or the previous song.
class _Cover extends StatelessWidget {
  const _Cover({
    required this.enabled,
    required this.swipes,
    required this.child,
  });

  final bool enabled;
  final bool swipes;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final playback = LookPlayback.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onLongPress: LookHost.of(context)?.onCustomize,
      onHorizontalDragEnd: !swipes
          ? null
          : (details) {
              final speed = details.primaryVelocity ?? 0;
              if (speed.abs() < 280) return;
              speed < 0 ? playback.skipNext() : playback.skipPrevious();
            },
      child: child,
    );
  }
}

/// How far a finger on the page moves the song to the side, in pixels.
class LookSwipe extends InheritedWidget {
  const LookSwipe({super.key, required this.offset, required super.child});

  final ValueListenable<double> offset;

  static ValueListenable<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LookSwipe>()?.offset;

  @override
  bool updateShouldNotify(LookSwipe old) => offset != old.offset;
}

/// Moves with [offset]; [child] keeps its state where nothing moves it.
class _Swiped extends StatelessWidget {
  const _Swiped({
    required this.offset,
    required this.scale,
    required this.child,
  });

  static const _still = AlwaysStoppedAnimation<double>(0);

  final ValueListenable<double>? offset;
  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: offset ?? _still,
    builder: (context, offset, child) => Transform.translate(
      offset: Offset(offset / scale, 0),
      transformHitTests: false,
      child: child,
    ),
    child: child,
  );
}

/// Moves a part to its new place and fades it in and out.
class LookPlaced extends StatefulWidget {
  const LookPlaced({
    super.key,
    required this.item,
    required this.shift,
    required this.jumps,
    required this.builder,
    this.onTravel,
    this.shade = 0,
    this.shadeBelow = 0,
    this.outset = 0,
  });

  /// Null while the part does not show.
  final LookItem? item;
  final Offset shift;
  final bool jumps;
  final double shade;

  /// How far down past its item the shade goes on.
  final double shadeBelow;

  /// How far the part reaches past its item on every side.
  final double outset;
  final Widget Function(BuildContext context, LookItem item) builder;

  /// Keeps the editor's hit test on the moving part. Null at rest.
  final ValueChanged<LookItem?>? onTravel;

  @override
  State<LookPlaced> createState() => _LookPlacedState();
}

class _LookPlacedState extends State<LookPlaced> with TickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, value: 1);
  late final AnimationController _show;
  bool _reduced = false;
  Curve _curve = Curves.linear;
  LookItem? _from;
  LookItem? _to;

  @override
  void initState() {
    super.initState();
    _to = widget.item;
    _show = AnimationController(vsync: this, value: _to == null ? 0 : 1)
      ..addStatusListener(_fadeEnded);
  }

  // FadeTransition handles every intermediate frame. Only the end of a
  // fade out removes the part from the stack.
  void _fadeEnded(AnimationStatus status) {
    if (status == AnimationStatus.completed && widget.item == null) {
      setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MaterialMotionScope.reduced(context);
    if (!_reduced) return;
    if (_move.isAnimating) _move.stop();
    if (_show.isAnimating) _show.value = widget.item == null ? 0 : 1;
  }

  LookItem get _now {
    final to = _to!;
    final from = _from;
    final t = _move.isAnimating ? _curve.transform(_move.value) : 1.0;
    if (from == null || t == 1) return to;
    double mix(double a, double b) => lerpDouble(a, b, t)!;
    return LookItem(
      cx: mix(from.cx, to.cx),
      cy: mix(from.cy, to.cy),
      // A spring may pass its end, a size may not pass zero.
      w: math.max(1, mix(from.w, to.w)),
      h: math.max(1, mix(from.h, to.h)),
      turn: mix(from.turn, to.turn),
      // So letters grow and go to the other side along with their box.
      size: math.max(0, mix(from.size, to.size)),
      align: mix(from.align, to.align),
    );
  }

  @override
  void didUpdateWidget(LookPlaced old) {
    super.didUpdateWidget(old);
    final item = widget.item;
    if ((item == null) != (old.item == null)) {
      final fade = AppMotion.effects(
        context,
        const AppMotionSpec(Duration(milliseconds: 180), Curves.easeOut),
      );
      if (_reduced || fade.duration == Duration.zero) {
        _show.value = item == null ? 0 : 1;
      } else {
        _show.animateTo(
          item == null ? 0 : 1,
          duration: fade.duration,
          curve: fade.curve,
        );
      }
    }
    if (item == null) return;
    if (widget.jumps || _reduced || old.item == null) {
      if (_move.isAnimating) _move.stop();
      _from = null;
      _to = item;
      return;
    }
    if (item == _to) return;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 420), Curves.easeOutCubic),
    );
    if (motion.duration == Duration.zero) {
      _move.stop();
      _from = null;
      _to = item;
      return;
    }
    _from = _now;
    _to = item;
    _curve = motion.curve;
    _move
      ..duration = motion.duration
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _move.dispose();
    _show.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _move,
    builder: (context, _) {
      if (_to == null || widget.item == null && _show.value == 0) {
        return const Positioned(child: SizedBox());
      }
      final item = _now;
      widget.onTravel?.call(
        _move.isAnimating && widget.item != null ? item : null,
      );
      Widget child = widget.builder(context, item);
      if (widget.shade > 0) {
        child = CustomPaint(
          painter: LookShadePainter(
            color: Theme.of(context).colorScheme.surface,
            strength: widget.shade,
            below: widget.shadeBelow,
          ),
          child: child,
        );
      }
      final outset = widget.outset;
      return Positioned(
        left: item.left + widget.shift.dx - outset,
        top: item.top + widget.shift.dy - outset,
        width: item.w + outset * 2,
        height: item.h + outset * 2,
        child: Transform.rotate(
          angle: item.turn,
          child: IgnorePointer(
            ignoring: widget.item == null,
            child: FadeTransition(opacity: _show, child: child),
          ),
        ),
      );
    },
  );
}
