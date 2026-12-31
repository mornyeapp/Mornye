import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_look_editor.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/utils/look_curve.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_look/look_art.dart';
import 'package:mornye/widgets/player_look/look_clock.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';
import 'package:mornye/widgets/player_look/look_names.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart' show lookPageDark;
import 'package:mornye/widgets/player_look/look_preview.dart';
import 'package:mornye/widgets/player_look/look_sticker.dart';
import 'package:mornye/widgets/player_look/look_timeline.dart';
import 'package:mornye/widgets/player_look/look_words.dart';
import 'package:mornye/widgets/settings_group.dart';

/// What a player is put together from, one group of choices each.
enum LookSection {
  clock,
  date,
  layout,
  cover,
  pictures,
  title,
  timeline,
  buttons,
  parts,
  color;

  /// The groups [look] has on [form]: the parts of a lock screen always stand
  /// free, and a computer that is left alone has no buttons.
  static List<LookSection> of(PlayerLook look, LookForm form) => [
    for (final section in values)
      if (switch (section) {
        clock || date => look.isLock,
        layout => !look.isLock,
        buttons => !look.isLock || form != LookForm.computer,
        _ => true,
      })
        section,
  ];

  String nameIn(AppLocalizations l10n) => switch (this) {
    clock => l10n.lockPlayerLookClock,
    date => l10n.editMetadataFieldDate,
    layout => l10n.playerLookTabLayout,
    cover => l10n.playerLookTabCover,
    pictures => l10n.playerLookTabPictures,
    title => l10n.playerLookTabTitle,
    timeline => l10n.playerLookTabTimeline,
    buttons => l10n.playerLookTabButtons,
    parts => l10n.playerLookTabParts,
    color => l10n.playerLookTabColor,
  };

  /// The part whose outline shows while these choices are open.
  String? get slot => switch (this) {
    clock => LookSlot.clock,
    date => LookSlot.date,
    cover => LookSlot.cover,
    title => LookSlot.title,
    timeline => LookSlot.line,
    buttons => LookSlot.buttons,
    parts => LookSlot.parts,
    _ => null,
  };

  /// Whether it holds a slider, which follows the finger.
  bool get slides => this == pictures || this == clock;

  static LookSection? ofPart(String? name) => switch (name) {
    null => null,
    LookSlot.clock => clock,
    LookSlot.date => date,
    LookSlot.cover => cover,
    LookSlot.title => title,
    LookSlot.line => timeline,
    LookSlot.buttons => buttons,
    LookSlot.parts ||
    LookSlot.volume ||
    LookSlot.lyric ||
    LookSlot.next ||
    LookSlot.lock => parts,
    _ => pictures,
  };
}

/// Where a picture goes that people tap.
enum LookPictureUse { background, sticker, cover }

/// What the choices ask of the page around them.
class LookOptionsHost {
  const LookOptionsHost({
    required this.use,
    required this.onUse,
    required this.pictures,
    required this.onAddPicture,
    required this.onPicture,
    required this.onForget,
    required this.onWords,
    required this.onSection,
    required this.onMove,
    required this.canReset,
    required this.onReset,
  });

  final LookPictureUse use;
  final ValueChanged<LookPictureUse> onUse;

  /// The pictures people added, the newest first.
  final List<String> pictures;
  final VoidCallback onAddPicture;
  final ValueChanged<String> onPicture;

  /// Deletes a picture people added.
  final ValueChanged<String> onForget;

  /// Asks for words: new ones, or those of the sticker that is chosen.
  final void Function({required bool edit}) onWords;
  final ValueChanged<LookSection> onSection;

  /// Makes the player large to move its parts; null where it is already.
  final VoidCallback? onMove;

  /// Whether a player differs from the ready one it started from, and what
  /// makes it that one again.
  final bool Function(PlayerLook look) canReset;
  final VoidCallback onReset;
}

class LookOptions extends StatelessWidget {
  const LookOptions({
    super.key,
    required this.section,
    required this.editor,
    required this.host,
    required this.app,
    required this.cover,
  });

  final LookSection section;
  final PlayerLookEditor editor;
  final LookOptionsHost host;
  final ColorScheme app;
  final ColorScheme cover;

  PlayerLook get _look => editor.look;
  bool get _phone => editor.form == LookForm.phone;
  bool get _free => _look.layout == LookLayout.free;

  @override
  Widget build(BuildContext context) => switch (section) {
    LookSection.clock => _clock(context),
    LookSection.date => _date(context),
    LookSection.layout => _layout(context),
    LookSection.cover => _cover(context),
    LookSection.pictures => _Pictures(editor: editor, host: host),
    LookSection.title => _title(context),
    LookSection.timeline => _timeline(context),
    LookSection.buttons => _buttons(context),
    LookSection.parts => _parts(context),
    LookSection.color => _color(context),
  };

  Widget _clock(BuildContext context) {
    final l10n = context.l10n;
    final clock = _look.clock!;
    final shown = editor.shows(LookPart.clock);
    final dye = LookDye.of(cover.primary);
    final height = _phone ? 84.0 : 96.0;
    Widget choice<T extends Object>(
      List<T> values,
      String Function(T value) name,
      T selected,
      LookClock Function(LookClock clock, T value) to,
    ) => SettingsSegmentedChoice<T>(
      key: ValueKey(T),
      options: [
        for (final value in values)
          SettingsSegmentOption(value: value, label: name(value)),
      ],
      selected: selected,
      onChanged: (value) => editor.setClock((clock) => to(clock, value)),
    );
    return Column(
      children: [
        _Grid(
          across: 3,
          height: height,
          children: [
            for (final face in LookFace.values)
              _Tile(
                label: l10n.lookFaceName(face),
                chosen: shown && clock.face == face,
                onTap: () =>
                    editor.setClock((clock) => clock.copyWith(face: face)),
                child: Center(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final size = lookClockSize(
                        LookClock(face: face),
                        Size(constraints.maxWidth - 24, height - 38),
                      );
                      return SizedBox.fromSize(
                        // A thin line of a small tall one could not be seen.
                        size: face == LookFace.tall
                            ? Size(size.width, math.min(size.height, 40))
                            : size,
                        child: LookClockView(
                          clock: clock.copyWith(
                            face: face,
                            weight: face == LookFace.tall
                                ? math.max(.4, clock.weight)
                                : null,
                          ),
                          size: size,
                          dye: dye,
                          cover: (side) =>
                              LookCoverView(look: _look, side: side),
                          scale: MediaQuery.devicePixelRatioOf(context),
                          align: .5,
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
        _Extra(
          ready: shown,
          child: switch (clock.face) {
            LookFace.round || LookFace.tall || LookFace.dots => choice(
              LookFill.values,
              l10n.lookFillName,
              clock.fill,
              (clock, fill) => clock.copyWith(fill: fill),
            ),
            LookFace.flip => choice(
              LookCard.values,
              l10n.lookCardName,
              clock.card,
              (clock, card) => clock.copyWith(card: card),
            ),
            LookFace.tubes => choice(
              LookGlow.values,
              l10n.lookGlowName,
              clock.glow,
              (clock, glow) => clock.copyWith(glow: glow),
            ),
            LookFace.hands => choice(
              LookDial.values,
              l10n.lookDialName,
              clock.dial,
              (clock, dial) => clock.copyWith(dial: dial),
            ),
          },
        ),
        _Extra(
          shown: clock.face != LookFace.hands,
          ready: shown,
          child: SettingsSegmentedChoice<LookFlow>(
            options: [
              for (final flow in LookFlow.values)
                if (flow != LookFlow.column || clock.face != LookFace.tubes)
                  SettingsSegmentOption(
                    value: flow,
                    label: l10n.lookFlowName(flow),
                  ),
            ],
            selected: editor.clockFlow,
            onChanged: editor.stand,
          ),
        ),
        _Extra(
          shown: clock.face.weighs,
          ready: shown,
          child: _Slide(
            name: l10n.lockLookThickness,
            value: clock.weight,
            onChanged: (weight) => editor.run(
              (look) =>
                  look.copyWith(clock: look.clock!.copyWith(weight: weight)),
            ),
            onEnd: editor.endRun,
          ),
        ),
      ],
    );
  }

  Widget _date(BuildContext context) {
    final l10n = context.l10n;
    final date = _look.clock!.date;
    final shown = editor.shows(LookPart.date);
    final dye = LookDye.of(cover.primary);
    return Column(
      children: [
        _Grid(
          across: 3,
          height: _phone ? 96 : 100,
          children: [
            for (final to in LookDate.values)
              _Tile(
                label: l10n.lookDateName(to),
                chosen: shown && date == to,
                onTap: () => editor.setDate(to),
                child: Center(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final sheet = to == LookDate.sheet;
                      final size = sheet ? 11.0 : 16.0;
                      return SizedBox(
                        width: constraints.maxWidth - 16,
                        height: LookClock(date: to).dateHeight(size),
                        child: LookDateView(
                          date: to,
                          width: constraints.maxWidth - 16,
                          size: size,
                          align: .5,
                          dye: dye,
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
        _Extra(ready: shown, child: _aligned(context, LookSlot.date)),
      ],
    );
  }

  Widget _aligned(BuildContext context, String slot) {
    final l10n = context.l10n;
    return SettingsSegmentedChoice<double>(
      options: [
        SettingsSegmentOption(value: 0, label: l10n.playerLookLeft),
        SettingsSegmentOption(value: .5, label: l10n.playerLookCenter),
        SettingsSegmentOption(value: 1, label: l10n.playerLookRight),
      ],
      selected: editor.itemOf(slot)?.align ?? 0,
      onChanged: (align) => editor.align(align, slot),
    );
  }

  Widget _layout(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.labelMedium!;
    final radius = _phone ? 12.0 : 8.0;
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final layout in LookLayout.values) ...[
              if (layout.index > 0) const SizedBox(width: 8),
              Expanded(
                child: _Choice(
                  label: l10n.lookLayoutName(layout),
                  chosen: _look.layout == layout,
                  radius: radius,
                  onTap: () => editor.setLayout(layout),
                  under: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      l10n.lookLayoutName(layout),
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      softWrap: false,
                      textAlign: TextAlign.center,
                      style: text.copyWith(
                        letterSpacing: 0,
                        color: _look.layout == layout
                            ? scheme.primary
                            : scheme.onSurface,
                      ),
                    ),
                  ),
                  child: AspectRatio(
                    aspectRatio: LookPreview.aspectOf(editor.form),
                    child: LookStill(
                      child: LookThumbnail(
                        look: editor.inLayout(layout),
                        form: editor.form,
                        app: app,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        _Extra(
          shown: _look.layout == LookLayout.side,
          child: SettingsSegmentedChoice<bool>(
            options: [
              SettingsSegmentOption(
                value: true,
                label: l10n.playerLookLeftHand,
              ),
              SettingsSegmentOption(
                value: false,
                label: l10n.playerLookRightHand,
              ),
            ],
            selected: _look.leftHand,
            onChanged: (left) =>
                editor.change((look) => look.copyWith(leftHand: left)),
          ),
        ),
        if (host.onMove case final move?)
          _Extra(
            shown: _free,
            child: SizedBox(
              width: double.infinity,
              child: ExpressiveButton(
                tonal: true,
                onPressed: move,
                icon: const Icon(Icons.open_with, size: 18),
                child: Text(l10n.playerLookMoveParts),
              ),
            ),
          ),
      ],
    );
  }

  Widget _cover(BuildContext context) {
    final l10n = context.l10n;
    final height = _phone ? 92.0 : 104.0;
    final scheme = Theme.of(context).colorScheme;
    final finishes = LookFinish.of(_look.art).toList();
    final shown = editor.shows(LookPart.cover);
    return Column(
      children: [
        _Grid(
          across: 4,
          height: height,
          children: [
            for (final art in LookArt.values)
              _Tile(
                label: l10n.lookArtName(art),
                chosen: shown && _look.art == art,
                onTap: () => editor.dress(
                  LookPart.cover,
                  (look) => look.copyWith(art: art),
                ),
                child: Center(
                  child: SizedBox(
                    width: height - 38,
                    height: (height - 38) * art.tall,
                    child: art == LookArt.words
                        ? _Words(size: height - 38)
                        : LookArtView(
                            look: _look.copyWith(art: art),
                            art: art,
                            cover: cover,
                            radius: 8,
                            touches: false,
                          ),
                  ),
                ),
              ),
            _Tile(
              label: l10n.playerLookArtOwn,
              chosen: shown && _look.picture != null,
              onTap: () {
                host.onUse(LookPictureUse.cover);
                host.onSection(LookSection.pictures);
              },
              child: Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.square(
                    dimension: height - 38,
                    child: switch (_look.picture) {
                      final id? => _Thumb(id: id),
                      null => ColoredBox(
                        color: scheme.surfaceContainerHighest,
                        child: Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 26,
                          color: scheme.onSurface,
                        ),
                      ),
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
        _Extra(
          ready: shown,
          child: SettingsSegmentedChoice<LookFinish>(
            options: [
              for (final finish in finishes)
                SettingsSegmentOption(
                  value: finish,
                  label: l10n.lookFinishName(finish),
                ),
            ],
            selected: _look.finish(_look.art),
            onChanged: (finish) =>
                editor.change((look) => look.withFinish(finish)),
          ),
        ),
      ],
    );
  }

  Widget _title(BuildContext context) {
    final l10n = context.l10n;
    final title = LookPlayback.of(context).title;
    final shown = editor.shows(LookPart.title);
    return Column(
      children: [
        _Grid(
          across: 2,
          height: _phone ? 90 : 84,
          children: [
            for (final style in LookTitle.values)
              _Tile(
                label: l10n.lookTitleName(style),
                chosen: shown && _look.title == style,
                onTap: () => editor.dress(
                  LookPart.title,
                  (look) => look.copyWith(title: style),
                ),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: lookTitleStyle(context, style, 24),
                    ),
                  ),
                ),
              ),
          ],
        ),
        _Extra(
          shown: _free,
          ready: shown,
          child: _aligned(context, LookSlot.title),
        ),
      ],
    );
  }

  Widget _shapes(BuildContext context, LookPart part, String row) {
    final slot = part == LookPart.timeline ? LookSlot.line : LookSlot.buttons;
    final l10n = context.l10n;
    final item = editor.itemOf(slot);
    return _Extra(
      shown: _free && item != null,
      ready: editor.shows(part),
      child: SettingsSegmentedChoice<LookShape>(
        options: [
          SettingsSegmentOption(value: LookShape.row, label: row),
          SettingsSegmentOption(
            value: LookShape.standing,
            label: l10n.playerLookStanding,
          ),
          SettingsSegmentOption(
            value: LookShape.large,
            label: l10n.playerLookLarge,
          ),
        ],
        selected: item == null ? LookShape.row : PlayerLookEditor.shapeOf(item),
        onChanged: (shape) => editor.shape(slot, shape),
      ),
    );
  }

  Widget _timeline(BuildContext context) {
    final l10n = context.l10n;
    final paths = [
      for (final path in LookPath.values)
        if (lookPathOn(path, _look.art) == path) path,
    ];
    final path = lookPathOn(_look.path, _look.art);
    final shown = editor.shows(LookPart.timeline);
    return Column(
      children: [
        _Extra(
          shown: lookMayCurve(_look),
          under: false,
          child: _Grid(
            across: paths.length,
            height: _phone ? 96 : 104,
            children: [
              for (final to in paths)
                _Tile(
                  label: l10n.lookPathName(to),
                  chosen: shown && path == to,
                  onTap: () => editor.setPath(to),
                  child: Center(
                    child: _PathSample(
                      look: _look.copyWith(path: to),
                      cover: cover,
                      size: _phone ? 58 : 66,
                    ),
                  ),
                ),
            ],
          ),
        ),
        _Grid(
          across: 2,
          height: _phone ? 90 : 84,
          children: [
            for (final line in LookLine.values)
              _Tile(
                label: l10n.lookLineName(line),
                chosen: shown && _look.line == line,
                onTap: () => editor.dress(
                  LookPart.timeline,
                  (look) => look.copyWith(line: line),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Center(
                    child: LayoutBuilder(
                      builder: (context, constraints) => SizedBox(
                        height: 44,
                        child: LookTimeline(
                          line: line,
                          size: Size(constraints.maxWidth, 44),
                          times: false,
                          sample: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (!editor.curved)
          _shapes(context, LookPart.timeline, l10n.playerLookLying),
      ],
    );
  }

  Widget _buttons(BuildContext context) {
    final l10n = context.l10n;
    final shown = editor.shows(LookPart.controls);
    return Column(
      children: [
        _Grid(
          across: 2,
          height: _phone ? 92 : 94,
          children: [
            for (final style in LookButtons.values)
              _Tile(
                label: l10n.lookButtonsName(style),
                chosen: shown && _look.buttons == style,
                onTap: () => editor.dress(
                  LookPart.controls,
                  (look) => look.copyWith(buttons: style),
                ),
                child: Center(
                  child: LayoutBuilder(
                    builder: (context, constraints) => LookTransport(
                      style: style,
                      size: Size(math.min(constraints.maxWidth - 32, 170), 42),
                    ),
                  ),
                ),
              ),
          ],
        ),
        _shapes(context, LookPart.controls, l10n.playerLookRow),
      ],
    );
  }

  Widget _parts(BuildContext context) {
    final page = editor.page;
    final missing = editor.missing;
    final lock = _look.isLock;
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final part in LookPart.values)
            if (part.isFor(editor.form, lock: lock) &&
                (_free || part.index >= LookPart.lyrics.index))
              AppChoiceChip(
                icon: AppIcon(LookTools.iconOf(part), size: 18),
                label: Text(
                  lock && part == LookPart.lyricLine
                      ? context.l10n.lockLookPageLyrics
                      : LookTools.labelOf(context, part),
                ),
                selected: page.parts.contains(part) && !missing.contains(part),
                onSelected: missing.contains(part)
                    ? null
                    : (_) => editor.toggle(part),
              ),
        ],
      ),
    );
  }

  Widget _color(BuildContext context) {
    final l10n = context.l10n;
    final pictures = _look.pictures.isNotEmpty;
    final colors = [
      for (final color in LookColor.values)
        if (color != LookColor.picture || pictures) color,
    ];
    final id =
        _look.background?.picture ??
        _look.picture ??
        _look.pictures.firstOrNull;
    return _Grid(
      across: colors.length > 4
          ? 3
          : _phone
          ? 2
          : 4,
      height: _phone ? 112 : 104,
      children: [
        for (final color in colors)
          _Tile(
            label: l10n.lookColorName(color),
            chosen: _look.color == color,
            onTap: () => editor.change((look) => look.copyWith(color: color)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
              child: Center(
                child: LookPictureBuilder(
                  id: id ?? readyLookPictures.first,
                  builder: (context, picture) => _ColorSample(
                    scheme: lookScheme(
                      color,
                      cover: cover,
                      app: app,
                      picture: id == null ? null : picture?.color,
                      dark: lookPageDark(_look, picture),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The player's cover with a timeline of its path, drawn small.
class _PathSample extends StatelessWidget {
  const _PathSample({
    required this.look,
    required this.cover,
    required this.size,
  });

  final PlayerLook look;
  final ColorScheme cover;
  final double size;

  @override
  Widget build(BuildContext context) {
    const page = Size.square(118);
    const outset = LookTimeline.outset;
    final art = look.art;
    final curved = look.path != LookPath.line;
    final fit = lookFitRing(look, art, Offset.zero & page);
    final spot = curved
        ? fit.cover
        : LookItem(cx: page.width / 2, cy: 44, w: art.tall == 1 ? 76 : 92);
    final line = curved ? fit.ring : const LookItem.box(8, 86, 102, 44);
    final past = curved ? outset : 0.0;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox.square(
          dimension: size,
          child: FittedBox(
            child: SizedBox.fromSize(
              size: page,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: spot.left,
                    top: spot.cy - spot.w * art.tall / 2,
                    width: spot.w,
                    height: spot.w * art.tall,
                    child: LookArtView(
                      look: look,
                      art: art,
                      cover: cover,
                      radius: spot.w * .14,
                      touches: false,
                    ),
                  ),
                  Positioned(
                    left: line.left - past,
                    top: line.top - past,
                    width: line.w + past * 2,
                    height: line.h + past * 2,
                    child: LookTimeline(
                      line: look.line,
                      size: Size(line.w, line.h),
                      curve: curved
                          ? lookCurve(
                              look,
                              art,
                              line,
                              rtl:
                                  Directionality.of(context) ==
                                  TextDirection.rtl,
                            )
                          : null,
                      times: false,
                      sample: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A slider with its name over it. What it changes is one step to undo.
class _Slide extends StatelessWidget {
  const _Slide({
    required this.name,
    required this.value,
    required this.onChanged,
    required this.onEnd,
  });

  final String name;
  final double value;
  final ValueChanged<double> onChanged;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelLarge,
        ),
      ),
      AppSlider(
        value: value.clamp(0, 1),
        semanticLabel: name,
        onChanged: onChanged,
        onChangeEnd: (_) => onEnd(),
      ),
    ],
  );
}

/// Room that opens for a choice only some players have, [under] the others
/// or over them.
class _Extra extends StatelessWidget {
  const _Extra({
    this.shown = true,
    this.ready = true,
    this.under = true,
    required this.child,
  });

  final bool shown;

  /// Without the part it is for it keeps its room, dimmed: adding that part
  /// must not move the choices below, which may be under the finger.
  final bool ready;
  final bool under;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 260), Curves.easeOutCubic),
    );
    return AnimatedSize(
      duration: motion.duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: shown
          ? Padding(
              padding: EdgeInsets.only(
                top: under ? 10 : 0,
                bottom: under ? 0 : 10,
              ),
              child: IgnorePointer(
                ignoring: !ready,
                child: ExcludeFocus(
                  excluding: !ready,
                  child: ExcludeSemantics(
                    excluding: !ready,
                    child: AnimatedOpacity(
                      opacity: ready ? 1 : .38,
                      duration: motion.duration,
                      child: child,
                    ),
                  ),
                ),
              ),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({
    required this.across,
    required this.height,
    required this.children,
  });

  final int across;
  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < children.length; i += across) ...[
        if (i > 0) const SizedBox(height: 8),
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = i; j < i + across; j++) ...[
                if (j > i) const SizedBox(width: 8),
                Expanded(
                  child: j < children.length ? children[j] : const SizedBox(),
                ),
              ],
            ],
          ),
        ),
      ],
    ],
  );
}

/// One of several choices: the chosen one takes an outline.
class _Choice extends StatefulWidget {
  const _Choice({
    required this.label,
    required this.chosen,
    required this.radius,
    required this.onTap,
    required this.child,
    this.under,
  });

  final String label;
  final bool chosen;
  final double radius;
  final VoidCallback onTap;
  final Widget child;
  final Widget? under;

  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    return Semantics(
      button: true,
      selected: widget.chosen,
      label: widget.label,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (down) => setState(() => _down = down),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          child: AnimatedScale(
            scale: _down ? .96 : 1,
            duration: motion.duration,
            curve: motion.curve,
            child: Column(
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(end: widget.chosen ? 1 : 0),
                  duration: motion.duration,
                  curve: motion.curve,
                  builder: (context, shown, child) => DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(widget.radius + 2.5),
                      border: Border.all(
                        width: 2.5 * shown.clamp(0, 1),
                        strokeAlign: BorderSide.strokeAlignOutside,
                        color: scheme.primary.withValues(
                          alpha: shown.clamp(0, 1),
                        ),
                      ),
                    ),
                    child: child,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(widget.radius),
                    child: widget.child,
                  ),
                ),
                ?widget.under,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A choice drawn as itself, with its name under it.
class _Tile extends StatefulWidget {
  const _Tile({
    super.key,
    required this.label,
    required this.chosen,
    required this.onTap,
    this.onHold,
    required this.child,
    this.named = true,
  });

  final String label;
  final bool chosen;
  final VoidCallback onTap;

  /// A long press, or the second button of a mouse.
  final VoidCallback? onHold;
  final Widget child;
  final bool named;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final chosen = widget.chosen;
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    final text = chosen ? scheme.onSecondaryContainer : scheme.onSurface;
    return Semantics(
      button: true,
      selected: chosen,
      label: widget.label,
      child: ExcludeSemantics(
        child: AnimatedScale(
          scale: _down ? .965 : 1,
          duration: motion.duration,
          curve: motion.curve,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: chosen ? 1 : 0),
            duration: motion.duration,
            curve: motion.curve,
            builder: (context, shown, child) {
              final t = shown.clamp(0.0, 1.0);
              return Material(
                animationDuration: Duration.zero,
                color: Color.lerp(
                  scheme.surfaceContainerHigh,
                  scheme.secondaryContainer,
                  t,
                ),
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14 + 8 * t),
                  side: t == 0
                      ? BorderSide.none
                      : BorderSide(color: scheme.primary, width: 2.5 * t),
                ),
                child: child,
              );
            },
            child: InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onHold,
              onSecondaryTap: widget.onHold,
              onHighlightChanged: (down) => setState(() => _down = down),
              child: Column(
                children: [
                  Expanded(
                    child: IgnorePointer(
                      child: ExcludeFocus(
                        child: LookStill(
                          // On the chosen tile the quiet colour is the
                          // tile's own.
                          child: chosen
                              ? Theme(
                                  data: theme.copyWith(
                                    colorScheme: scheme.copyWith(
                                      secondaryContainer: Color.lerp(
                                        scheme.secondaryContainer,
                                        scheme.onSurface,
                                        .24,
                                      ),
                                      onSurface: text,
                                    ),
                                  ),
                                  child: widget.child,
                                )
                              : widget.child,
                        ),
                      ),
                    ),
                  ),
                  if (widget.named)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium!.copyWith(
                          letterSpacing: 0,
                          color: text,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Three lines of a song as the lyrics cover shows them.
class _Words extends StatelessWidget {
  const _Words({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final playback = LookPlayback.of(context);
    final scheme = Theme.of(context).colorScheme;
    final lines = playback.hasLyrics
        ? [
            for (final line in playback.metadata.lyrics.lines)
              if (line.text.trim().isNotEmpty) line.text.trim(),
          ].take(2).join('\n')
        : playback.title;
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        lines,
        maxLines: 3,
        overflow: TextOverflow.fade,
        style: lookTitleStyle(
          context,
          LookTitle.heavy,
          size * .2,
        ).copyWith(height: 1.12, color: scheme.onSurface),
      ),
    );
  }
}

/// A cover, two lines and a button in the colours of [scheme].
class _ColorSample extends StatelessWidget {
  const _ColorSample({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = math.min(constraints.maxWidth, 118.0);
      final cover = width > 95;
      Widget bar(double share, double height, Color color) =>
          FractionallySizedBox(
            widthFactor: share,
            child: SizedBox(
              height: height,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: color,
                  shape: const StadiumBorder(),
                ),
              ),
            ),
          );
      return Container(
        width: width,
        height: constraints.maxHeight,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            if (cover) ...[
              AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: PlayerArtwork(
                    artUri: LookPlayback.of(context).artUri,
                    colorScheme: scheme,
                    cacheWidth: PlayerArtwork.miniCacheWidth,
                    iconSize: 20,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(1, 8, scheme.onSurface),
                  const SizedBox(height: 5),
                  bar(.6, 6, scheme.onSurfaceVariant),
                  const Spacer(),
                  bar(1, 12, scheme.primary),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// A picture in a small square: filled by a photo, or a cut-out whole.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.id});

  final String id;

  @override
  Widget build(BuildContext context) => FutureBuilder<LookPicture?>(
    key: ValueKey('thumbnail:$id'),
    future: LookPictures.instance.thumbnail(id),
    initialData: LookPictures.instance.peek(id, preview: true),
    builder: (context, snapshot) {
      final picture = snapshot.data;
      return picture == null
          ? const SizedBox.expand()
          : Padding(
              padding: EdgeInsets.all(picture.cutOut ? 8 : 0),
              child: RawImage(
                image: picture.image,
                width: double.infinity,
                height: double.infinity,
                fit: picture.cutOut ? BoxFit.contain : BoxFit.cover,
                filterQuality: FilterQuality.medium,
              ),
            );
    },
  );
}

/// The pictures of the app and people's own, and what one can do where it is
/// used.
class _Pictures extends StatelessWidget {
  const _Pictures({required this.editor, required this.host});

  final PlayerLookEditor editor;
  final LookOptionsHost host;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final look = editor.look;
    final sticker = editor.sticker;
    final ids = [...host.pictures, ...readyLookPictures];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsSegmentedChoice<LookPictureUse>(
          options: [
            SettingsSegmentOption(
              value: LookPictureUse.background,
              label: l10n.playerLookBackground,
            ),
            SettingsSegmentOption(
              value: LookPictureUse.sticker,
              label: l10n.playerLookSticker,
            ),
            SettingsSegmentOption(
              value: LookPictureUse.cover,
              label: l10n.playerLookOnCover,
            ),
          ],
          selected: host.use,
          onChanged: host.onUse,
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 72,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: ids.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              if (i == 0) return _AddTile(onTap: host.onAddPicture);
              final id = ids[i - 1];
              return SizedBox(
                width: 72,
                child: _Tile(
                  key: ValueKey(id),
                  label: l10n.playerLookPicture,
                  named: false,
                  chosen: switch (host.use) {
                    LookPictureUse.background => look.background?.picture == id,
                    LookPictureUse.sticker => sticker?.picture == id,
                    LookPictureUse.cover => look.picture == id,
                  },
                  onTap: () => host.onPicture(id),
                  onHold: host.pictures.contains(id)
                      ? () => host.onForget(id)
                      : null,
                  child: _Thumb(id: id),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        switch (host.use) {
          LookPictureUse.background => _background(context),
          LookPictureUse.sticker => _sticker(context),
          LookPictureUse.cover => _onCover(context),
        },
      ],
    );
  }

  Widget _hint(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium!.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _action(String label, IconData icon, VoidCallback onTap) =>
      ExpressiveButton(
        tonal: true,
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        child: Text(label),
      );

  Widget _background(BuildContext context) {
    final l10n = context.l10n;
    final background = editor.look.background;
    if (background == null) {
      return _hint(
        context,
        editor.look.isLock
            ? l10n.lockLookBackgroundHint
            : l10n.playerLookBackgroundHint,
      );
    }
    Widget slider(
      String name,
      double value,
      LookBackground Function(LookBackground background, double value) to,
    ) => Expanded(
      child: _Slide(
        name: name,
        value: value,
        onChanged: (value) => editor.run(
          (look) =>
              look.copyWith(background: () => to(look.background!, value)),
        ),
        onEnd: editor.endRun,
      ),
    );
    return Column(
      children: [
        Row(
          children: [
            slider(
              l10n.playerLookFade,
              background.fade / LookBackground.maxFade,
              (background, value) =>
                  background.copyWith(fade: value * LookBackground.maxFade),
            ),
            const SizedBox(width: 12),
            slider(
              l10n.playerLookBlur,
              background.blur,
              (background, value) => background.copyWith(blur: value),
            ),
            const SizedBox(width: 12),
            slider(
              l10n.playerLookSize,
              (background.zoom - 1) / (LookBackground.maxZoom - 1),
              (background, value) => background.copyWith(
                zoom: 1 + value * (LookBackground.maxZoom - 1),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppChoiceChip(
                icon: const AppIcon(Icons.water_drop_outlined, size: 18),
                label: Text(l10n.playerLookTinted),
                selected: background.tint,
                onSelected: (on) => editor.change(
                  (look) => look.copyWith(
                    background: () => look.background!.copyWith(tint: on),
                  ),
                ),
              ),
              _action(l10n.dialogRemove, Icons.delete_outline, () {
                editor
                  ..select(PlayerLookEditor.background)
                  ..removeSelected();
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sticker(BuildContext context) {
    final l10n = context.l10n;
    final sticker = editor.sticker;
    if (sticker == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _hint(
            context,
            editor.look.isLock
                ? l10n.lockLookStickerHint
                : l10n.playerLookStickerHint,
          ),
          _action(
            l10n.playerLookAddWords,
            Icons.title,
            () => host.onWords(edit: false),
          ),
        ],
      );
    }
    final words = sticker.words != null;
    final top = editor.isTop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsSegmentedChoice<StickerStyle>(
          options: [
            for (final style
                in words ? LookSticker.wordStyles : LookSticker.pictureStyles)
              SettingsSegmentOption(
                value: style,
                label: l10n.lookStickerStyleName(style),
              ),
          ],
          selected: sticker.style,
          onChanged: (style) => editor.changeWords(
            sticker.id,
            style: style,
            tall: (sticker) =>
                lookStickerTall(context, sticker, editor.look.title),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Flexible(
              child: _action(
                words ? l10n.playerLookEditWords : l10n.playerLookAddWords,
                Icons.title,
                () => host.onWords(edit: words),
              ),
            ),
            const SizedBox(width: 8),
            AppIconButton.filledTonal(
              tooltip: top ? l10n.playerLookToBack : l10n.playerLookToFront,
              onPressed: editor.toggleFront,
              icon: AppIcon(top ? Icons.flip_to_back : Icons.flip_to_front),
            ),
            const SizedBox(width: 8),
            AppIconButton.filledTonal(
              tooltip: l10n.dialogRemove,
              onPressed: editor.removeSelected,
              icon: const AppIcon(Icons.delete_outline),
            ),
          ],
        ),
      ],
    );
  }

  Widget _onCover(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _hint(context, l10n.playerLookOnCoverHint),
        AppChoiceChip(
          icon: const AppIcon(Icons.image_outlined, size: 18),
          label: Text(l10n.playerLookSongCover),
          selected: editor.look.picture == null,
          onSelected: (_) => editor.setCover(null),
        ),
      ],
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 72,
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_photo_alternate_outlined, color: scheme.primary),
              const SizedBox(height: 4),
              Text(
                context.l10n.shelfAdd,
                maxLines: 1,
                style: Theme.of(
                  context,
                ).textTheme.labelMedium!.copyWith(color: scheme.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reads the pictures people added, once and after each new one.
mixin LookAddedPictures<T extends StatefulWidget> on State<T> {
  List<String> addedPictures = const [];

  Future<void> readAddedPictures() async {
    final ids = await LookPictures.instance.added();
    if (mounted) setState(() => addedPictures = ids);
  }

  @override
  void initState() {
    super.initState();
    unawaited(readAddedPictures());
  }
}
