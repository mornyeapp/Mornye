import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';

/// Where a part of a lock screen stands until it is moved.
const lockLookStart = <LookForm, Map<String, LookItem>>{
  LookForm.phone: {
    LookSlot.clock: LookItem.box(24, 112, 364, 100),
    LookSlot.date: LookItem.box(24, 72, 364, 26, size: 19),
    LookSlot.cover: LookItem.spot(206, 372, 300),
    LookSlot.title: LookItem.box(24, 566, 364, 70, size: 32),
    LookSlot.line: LookItem.box(24, 646, 364, 44),
    LookSlot.buttons: LookItem.box(24, 718, 364, 88),
    LookSlot.parts: LookItem.box(24, 830, 150, 50),
    LookSlot.lock: LookItem.box(340, 831, 48, 48),
    LookSlot.lyric: LookItem.box(24, 232, 364, 300),
    LookSlot.next: LookItem.box(20, 500, 372, 60),
  },
  LookForm.tablet: {
    LookSlot.clock: LookItem.box(716, 96, 508, 140),
    LookSlot.date: LookItem.box(716, 56, 508, 30, size: 23),
    LookSlot.cover: LookItem.spot(340, 400, 568),
    LookSlot.title: LookItem.box(716, 386, 508, 90, size: 44),
    LookSlot.line: LookItem.box(716, 526, 508, 44),
    LookSlot.buttons: LookItem.box(716, 612, 508, 88),
    LookSlot.parts: LookItem.box(716, 718, 190, 50),
    LookSlot.lock: LookItem.box(1176, 719, 48, 48),
    LookSlot.lyric: LookItem.box(56, 84, 600, 620),
    LookSlot.next: LookItem.box(712, 300, 516, 60),
  },
  LookForm.computer: {
    LookSlot.clock: LookItem.box(800, 110, 576, 158),
    LookSlot.date: LookItem.box(800, 66, 576, 32, size: 26),
    LookSlot.cover: LookItem.spot(400, 450, 660),
    LookSlot.title: LookItem.box(800, 600, 576, 100, size: 52),
    LookSlot.line: LookItem.box(800, 740, 576, 44),
    LookSlot.buttons: LookItem.box(800, 640, 576, 92),
    LookSlot.parts: LookItem.box(800, 780, 190, 52),
    LookSlot.lock: LookItem.box(1328, 800, 48, 48),
    LookSlot.lyric: LookItem.box(72, 90, 660, 720),
    LookSlot.next: LookItem.box(796, 380, 584, 60),
  },
};

Map<LookForm, LookPage> _pages(
  Map<LookForm, Map<String, LookItem>> items, {
  Set<LookPart> add = const {},
  Set<LookPart> cut = const {},
  Map<LookForm, List<LookSticker>> stickers = const {},
}) => {
  for (final form in LookForm.values)
    form: LookPage(
      parts: {...PlayerLook.baseLockParts(form), ...add}..removeAll(cut),
      items: {...lockLookStart[form]!, ...items[form]!},
      stickers: stickers[form] ?? const [],
    ),
};

PlayerLook _lock(
  String id, {
  LookArt art = LookArt.cover,
  Map<LookArt, LookFinish> finishes = const {},
  LookTitle title = LookTitle.round,
  LookLine line = LookLine.wave,
  LookButtons buttons = LookButtons.soft,
  LookColor color = LookColor.cover,
  LookBackground? background,
  required LookClock clock,
  required Map<LookForm, LookPage> pages,
}) => PlayerLook(
  id: id,
  layout: LookLayout.free,
  art: art,
  finishes: finishes,
  title: title,
  line: line,
  buttons: buttons,
  color: color,
  background: background,
  clock: clock,
  pages: pages,
);

/// Which of the app's own lock screens [look] is, as it always had them.
/// Null for the ones that are put together from parts, and for a player,
/// which can have the same id.
LockPlayerStyle? lockStyleOf(PlayerLook look) =>
    look.isLock ? LockPlayerStyle.values.asNameMap()[look.id] : null;

/// The lock screen in [json], which can be one that comes with the app.
PlayerLook? lockLookFrom(Object? json) =>
    PlayerLook.fromJson(json) ??
    (json is Map
        ? readyLockLooks
              .where((look) => look.id == json['id'] && json['base'] == null)
              .firstOrNull
        : null);

/// Whether the lyrics are a large part of [look] by themselves.
bool lockLookSings(PlayerLook look, LookForm form) {
  final page = look.page(form);
  final box =
      page.items[LookSlot.lyric] ?? lockLookStart[form]![LookSlot.lyric]!;
  return page.parts.contains(LookPart.lyricLine) && box.h >= 240;
}

/// [look] after its lyrics were opened, or closed where they are a part of
/// it: laid out as the app's own page for that, in its own colors, letters
/// and buttons.
PlayerLook lockLookTurned(PlayerLook look, {required bool lyrics}) {
  final clock = look.clock!;
  final fits = const {
    LookFace.round,
    LookFace.tall,
    LookFace.dots,
  }.contains(clock.face);
  final usual =
      readyLockLooks[lyrics
          ? LockPlayerStyle.lyrics.index
          : LockPlayerStyle.clock.index];
  final background = look.background;
  return look.copyWith(
    art: look.art == LookArt.words ? LookArt.cover : null,
    path: LookPath.line,
    leftHand: false,
    background: background == null || background.fade >= .62 || !lyrics
        ? null
        : () => background.copyWith(fade: .62),
    clock: clock.copyWith(
      face: fits || !lyrics ? null : LookFace.round,
      fill: fits || !lyrics ? null : LookFill.color,
      date: clock.date == LookDate.sheet ? LookDate.long : null,
    ),
    pages: {
      for (final form in LookForm.values)
        form: usual
            .page(form)
            .copyWith(
              parts: {
                for (final part in usual.page(form).parts)
                  if (!part.isButton) part,
                for (final part in look.page(form).parts)
                  if (part.isButton) part,
              },
            ),
    },
  );
}

const _smallButtons = {LookPart.favorite, LookPart.lyrics};

/// A lock screen with nothing but the time on [form]. The other forms have
/// the usual parts until they are changed as well.
PlayerLook blankLockLook(LookForm form) => _lock(
  PlayerLook.blankId,
  clock: const LookClock(),
  pages: {
    form: LookPage(parts: const {LookPart.clock}, items: lockLookStart[form]!),
  },
);

/// The lock screens that come with the app. The first three are drawn by the
/// app's own page until they are changed: see [lockStyleOf].
final List<PlayerLook> readyLockLooks = [
  _lock(
    LockPlayerStyle.clock.name,
    clock: const LookClock(fill: LookFill.cover, weight: 1),
    pages: _pages(const {
      LookForm.phone: {
        LookSlot.clock: LookItem.box(24, 112, 364, 430),
        LookSlot.cover: LookItem.spot(56, 608, 64),
        LookSlot.title: LookItem.box(104, 578, 284, 60, size: 25),
      },
      LookForm.tablet: {
        LookSlot.clock: LookItem.box(56, 86, 574, 628),
        LookSlot.cover: LookItem.spot(770, 430, 108),
        LookSlot.title: LookItem.box(844, 384, 380, 90, size: 40),
        LookSlot.date: LookItem.box(716, 84, 508, 34, size: 27),
      },
      LookForm.computer: {
        LookSlot.clock: LookItem.box(80, 96, 600, 708),
        LookSlot.cover: LookItem.spot(896, 520, 192),
        LookSlot.title: LookItem.box(800, 628, 576, 90, size: 50),
        LookSlot.date: LookItem.box(800, 100, 576, 40, size: 32),
      },
    }),
  ),
  _lock(
    LockPlayerStyle.cover.name,
    finishes: const {LookArt.cover: LookFinish.sharp},
    clock: const LookClock(weight: 1),
    pages: _pages(const {
      LookForm.phone: {
        LookSlot.cover: LookItem.spot(206, 206, 412),
        LookSlot.line: LookItem.box(0, 390, 412, 44),
        LookSlot.clock: LookItem.box(20, 474, 372, 102),
        LookSlot.date: LookItem.box(24, 594, 364, 24, size: 18),
        LookSlot.title: LookItem.box(24, 630, 364, 66, size: 28),
      },
      LookForm.tablet: {
        LookSlot.cover: LookItem.spot(400, 400, 800),
        LookSlot.line: LookItem.box(778, 60, 44, 670),
        LookSlot.clock: LookItem.box(866, 92, 366, 101),
        LookSlot.date: LookItem.box(870, 212, 354, 30, size: 23),
        LookSlot.title: LookItem.box(870, 404, 354, 90, size: 40),
        LookSlot.buttons: LookItem.box(870, 520, 354, 88),
        LookSlot.parts: LookItem.box(870, 628, 150, 50),
        LookSlot.lock: LookItem.box(1176, 629, 48, 48),
      },
      LookForm.computer: {
        LookSlot.cover: LookItem.spot(450, 450, 900),
        LookSlot.line: LookItem.box(878, 60, 44, 770),
        LookSlot.clock: LookItem.box(968, 84, 408, 113),
        LookSlot.date: LookItem.box(973, 218, 400, 34, size: 26),
        LookSlot.title: LookItem.box(973, 660, 400, 110, size: 50),
      },
    }),
  ),
  _lock(
    LockPlayerStyle.lyrics.name,
    clock: const LookClock(weight: 1),
    pages: _pages(
      const {
        LookForm.phone: {
          LookSlot.clock: LookItem.box(22, 72, 168, 46),
          LookSlot.date: LookItem.box(24, 132, 364, 24, size: 17),
          LookSlot.lyric: LookItem.box(24, 176, 364, 372),
          LookSlot.cover: LookItem.spot(56, 608, 64),
          LookSlot.title: LookItem.box(104, 578, 284, 60, size: 25),
        },
        LookForm.tablet: {
          LookSlot.clock: LookItem.box(784, 90, 440, 121),
          LookSlot.date: LookItem.box(790, 232, 434, 30, size: 23),
          LookSlot.lyric: LookItem.box(56, 72, 660, 650),
          LookSlot.cover: LookItem.spot(836, 428, 96),
          LookSlot.title: LookItem.box(902, 388, 322, 80, size: 33),
          LookSlot.line: LookItem.box(788, 526, 436, 44),
          LookSlot.buttons: LookItem.box(788, 612, 436, 88),
          LookSlot.parts: LookItem.box(788, 718, 150, 50),
        },
        LookForm.computer: {
          LookSlot.clock: LookItem.box(920, 82, 450, 124),
          LookSlot.date: LookItem.box(926, 224, 444, 32, size: 25),
          LookSlot.lyric: LookItem.box(72, 82, 780, 730),
          LookSlot.cover: LookItem.spot(1000, 490, 148),
          LookSlot.title: LookItem.box(926, 588, 444, 90, size: 40),
          LookSlot.line: LookItem.box(926, 700, 444, 44),
        },
      },
      add: {LookPart.lyricLine},
    ),
  ),
  _lock(
    'record',
    art: LookArt.disc,
    color: LookColor.strong,
    clock: const LookClock(face: LookFace.tall, weight: .5),
    pages: _pages(
      const {
        LookForm.phone: {
          LookSlot.date: LookItem.box(24, 58, 300, 26, size: 18),
          LookSlot.clock: LookItem.box(24, 100, 364, 236),
          LookSlot.cover: LookItem.spot(206, 548, 470),
          LookSlot.title: LookItem.box(24, 744, 364, 60, size: 30),
          LookSlot.buttons: LookItem.box(24, 816, 364, 68),
          LookSlot.lock: LookItem.box(340, 47, 48, 48),
        },
        LookForm.tablet: {
          LookSlot.date: LookItem.box(56, 60, 400, 34, size: 26),
          LookSlot.clock: LookItem.box(56, 116, 520, 300),
          LookSlot.cover: LookItem.spot(900, 452, 780),
          LookSlot.title: LookItem.box(56, 500, 420, 100, size: 48),
          LookSlot.buttons: LookItem.box(56, 636, 420, 92),
          LookSlot.lock: LookItem.box(56, 736, 48, 48),
        },
        LookForm.computer: {
          LookSlot.date: LookItem.box(72, 72, 420, 36, size: 30),
          LookSlot.clock: LookItem.box(72, 132, 620, 360),
          LookSlot.cover: LookItem.spot(1010, 500, 900),
          LookSlot.title: LookItem.box(72, 640, 460, 120, size: 60),
        },
      },
      cut: {..._smallButtons, LookPart.timeline},
    ),
  ),
  _lock(
    'window',
    title: LookTitle.light,
    line: LookLine.straight,
    buttons: LookButtons.plain,
    color: LookColor.picture,
    background: const LookBackground(picture: 'asset:rain', fade: .16),
    clock: const LookClock(
      face: LookFace.tall,
      fill: LookFill.plain,
      weight: .12,
    ),
    pages: _pages(
      const {
        LookForm.phone: {
          LookSlot.date: LookItem.box(24, 96, 364, 28, size: 20, align: .5),
          LookSlot.clock: LookItem.box(46, 138, 320, 150),
          LookSlot.title: LookItem.box(24, 572, 364, 70, size: 32, align: .5),
        },
        LookForm.tablet: {
          LookSlot.date: LookItem.box(340, 96, 600, 36, size: 27, align: .5),
          LookSlot.clock: LookItem.box(340, 150, 600, 270),
          LookSlot.title: LookItem.box(340, 500, 600, 80, size: 38, align: .5),
          LookSlot.line: LookItem.box(400, 594, 480, 44),
          LookSlot.buttons: LookItem.box(400, 656, 480, 84),
          LookSlot.parts: LookItem.box(56, 718, 150, 50),
        },
        LookForm.computer: {
          LookSlot.date: LookItem.box(370, 130, 700, 40, size: 32, align: .5),
          LookSlot.clock: LookItem.box(370, 196, 700, 320),
          LookSlot.title: LookItem.box(370, 640, 700, 90, size: 44, align: .5),
          LookSlot.line: LookItem.box(450, 754, 540, 44),
        },
      },
      cut: {LookPart.cover},
    ),
  ),
  _lock(
    'dial',
    art: LookArt.disc,
    line: LookLine.straight,
    buttons: LookButtons.round,
    clock: const LookClock(face: LookFace.hands),
    pages: _pages(const {
      LookForm.phone: {
        LookSlot.date: LookItem.box(24, 72, 364, 28, size: 20, align: .5),
        LookSlot.clock: LookItem.box(24, 124, 364, 364),
        LookSlot.cover: LookItem.spot(206, 306, 306),
        LookSlot.title: LookItem.box(24, 540, 364, 74, size: 36, align: .5),
      },
      LookForm.tablet: {
        LookSlot.clock: LookItem.box(56, 90, 620, 620),
        LookSlot.cover: LookItem.spot(366, 400, 524),
        LookSlot.title: LookItem.box(760, 300, 464, 100, size: 50),
        LookSlot.date: LookItem.box(760, 100, 464, 34, size: 26),
        LookSlot.line: LookItem.box(760, 470, 464, 44),
        LookSlot.buttons: LookItem.box(760, 560, 464, 92),
        LookSlot.parts: LookItem.box(760, 676, 150, 50),
        LookSlot.lock: LookItem.box(1176, 677, 48, 48),
      },
      LookForm.computer: {
        LookSlot.clock: LookItem.box(80, 90, 720, 720),
        LookSlot.cover: LookItem.spot(440, 450, 610),
        LookSlot.date: LookItem.box(888, 116, 488, 38, size: 30),
        LookSlot.title: LookItem.box(888, 560, 488, 110, size: 58),
        LookSlot.line: LookItem.box(888, 730, 488, 44),
      },
    }),
  ),
  _lock(
    'bedside',
    art: LookArt.tape,
    finishes: const {LookArt.tape: LookFinish.tapeCream},
    title: LookTitle.heavy,
    line: LookLine.bar,
    buttons: LookButtons.joined,
    color: LookColor.strong,
    clock: const LookClock(
      face: LookFace.flip,
      card: LookCard.light,
      date: LookDate.sheet,
    ),
    pages: _pages(const {
      LookForm.phone: {
        LookSlot.clock: LookItem.box(24, 96, 364, 159),
        LookSlot.date: LookItem.box(24, 296, 130, 146, size: 30),
        LookSlot.cover: LookItem.spot(258, 408, 270, 4),
        LookSlot.title: LookItem.box(24, 536, 364, 80, size: 40),
        LookSlot.line: LookItem.box(24, 640, 364, 44),
        LookSlot.buttons: LookItem.box(24, 716, 364, 92),
        LookSlot.lock: LookItem.box(182, 834, 48, 48),
      },
      LookForm.tablet: {
        LookSlot.clock: LookItem.box(56, 96, 640, 280),
        LookSlot.date: LookItem.box(780, 96, 250, 280, size: 58),
        LookSlot.cover: LookItem.spot(330, 580, 440, -3),
        LookSlot.title: LookItem.box(780, 420, 444, 100, size: 54),
        LookSlot.line: LookItem.box(780, 550, 444, 44),
        LookSlot.buttons: LookItem.box(780, 634, 444, 92),
        LookSlot.lock: LookItem.box(1176, 96, 48, 48),
      },
      LookForm.computer: {
        LookSlot.clock: LookItem.box(72, 90, 780, 341),
        LookSlot.date: LookItem.box(930, 90, 305, 341, size: 71),
        LookSlot.cover: LookItem.spot(372, 660, 500, -3),
        LookSlot.title: LookItem.box(930, 566, 440, 110, size: 62),
        LookSlot.line: LookItem.box(930, 740, 440, 44),
      },
    }, cut: _smallButtons),
  ),
  _lock(
    'tubes',
    line: LookLine.straight,
    color: LookColor.picture,
    background: const LookBackground(
      picture: 'asset:train',
      fade: .5,
      blur: .32,
    ),
    clock: const LookClock(face: LookFace.tubes),
    pages: _pages(
      const {
        LookForm.phone: {
          LookSlot.date: LookItem.box(24, 118, 364, 28, size: 20, align: .5),
          LookSlot.clock: LookItem.box(24, 176, 364, 160),
          LookSlot.title: LookItem.box(24, 566, 364, 70, size: 34, align: .5),
        },
        LookForm.tablet: {
          LookSlot.date: LookItem.box(290, 84, 700, 36, size: 27, align: .5),
          LookSlot.clock: LookItem.box(290, 146, 700, 308),
          LookSlot.title: LookItem.box(340, 510, 600, 80, size: 40, align: .5),
          LookSlot.line: LookItem.box(400, 596, 480, 44),
          LookSlot.buttons: LookItem.box(400, 676, 480, 84),
          LookSlot.parts: LookItem.box(56, 718, 150, 50),
        },
        LookForm.computer: {
          LookSlot.date: LookItem.box(270, 110, 900, 40, size: 32, align: .5),
          LookSlot.clock: LookItem.box(270, 180, 900, 396),
          LookSlot.title: LookItem.box(370, 660, 700, 90, size: 46, align: .5),
          LookSlot.line: LookItem.box(450, 770, 540, 44),
        },
      },
      cut: {LookPart.cover},
    ),
  ),
  _lock(
    'fill',
    title: LookTitle.heavy,
    buttons: LookButtons.round,
    clock: const LookClock(
      face: LookFace.tall,
      fill: LookFill.song,
      weight: .95,
    ),
    pages: _pages(
      const {
        LookForm.phone: {
          LookSlot.clock: LookItem.box(24, 112, 364, 512),
          LookSlot.title: LookItem.box(24, 640, 364, 60, size: 28),
        },
        LookForm.tablet: {
          LookSlot.clock: LookItem.box(56, 72, 640, 656),
          LookSlot.date: LookItem.box(776, 80, 448, 34, size: 27),
          LookSlot.title: LookItem.box(776, 440, 448, 100, size: 50),
          LookSlot.buttons: LookItem.box(776, 590, 448, 92),
          LookSlot.parts: LookItem.box(776, 706, 150, 50),
          LookSlot.lock: LookItem.box(1176, 707, 48, 48),
        },
        LookForm.computer: {
          LookSlot.clock: LookItem.box(72, 76, 800, 748),
          LookSlot.date: LookItem.box(950, 84, 420, 38, size: 30),
          LookSlot.title: LookItem.box(950, 690, 420, 120, size: 60),
        },
      },
      cut: {LookPart.cover, LookPart.timeline},
    ),
  ),
  _lock(
    'board',
    title: LookTitle.plain,
    line: LookLine.sound,
    buttons: LookButtons.round,
    clock: const LookClock(face: LookFace.dots),
    pages: _pages(const {
      LookForm.phone: {
        LookSlot.date: LookItem.box(24, 66, 364, 26, size: 19),
        LookSlot.clock: LookItem.box(24, 108, 364, 102),
        LookSlot.cover: LookItem.spot(174, 390, 300),
      },
      LookForm.tablet: {
        LookSlot.clock: LookItem.box(56, 100, 700, 196),
        LookSlot.date: LookItem.box(56, 330, 500, 34, size: 26),
        LookSlot.cover: LookItem.spot(1010, 252, 344),
        LookSlot.title: LookItem.box(56, 456, 700, 90, size: 50),
        LookSlot.line: LookItem.box(56, 580, 700, 44),
        LookSlot.buttons: LookItem.box(56, 650, 400, 92),
        LookSlot.parts: LookItem.box(1074, 640, 150, 50),
        LookSlot.lock: LookItem.box(1176, 720, 48, 48),
      },
      LookForm.computer: {
        LookSlot.clock: LookItem.box(72, 100, 860, 241),
        LookSlot.date: LookItem.box(72, 380, 600, 38, size: 30),
        LookSlot.cover: LookItem.spot(1186, 290, 380),
        LookSlot.title: LookItem.box(72, 620, 700, 110, size: 60),
        LookSlot.line: LookItem.box(72, 762, 860, 44),
      },
    }),
  ),
  _lock(
    'desk',
    art: LookArt.tape,
    finishes: const {LookArt.tape: LookFinish.tapeClear},
    title: LookTitle.heavy,
    line: LookLine.straight,
    color: LookColor.picture,
    background: const LookBackground(
      picture: 'asset:dawn',
      fade: .36,
      zoom: 1.1,
    ),
    clock: const LookClock(
      fill: LookFill.plain,
      weight: 1,
      date: LookDate.short,
    ),
    pages: _pages(
      const {
        LookForm.phone: {
          LookSlot.date: LookItem.box(24, 78, 200, 28, size: 21),
          LookSlot.clock: LookItem.box(16, 122, 380, 104),
          LookSlot.cover: LookItem.spot(250, 440, 250, -8),
          LookSlot.title: LookItem.box(24, 580, 364, 66, size: 32),
          LookSlot.lock: LookItem.box(182, 834, 48, 48),
        },
        LookForm.tablet: {
          LookSlot.date: LookItem.box(56, 74, 300, 36, size: 28),
          LookSlot.clock: LookItem.box(56, 128, 760, 209),
          LookSlot.cover: LookItem.spot(380, 556, 420, -6),
          LookSlot.title: LookItem.box(716, 424, 508, 90, size: 46),
          LookSlot.line: LookItem.box(716, 536, 508, 44),
          LookSlot.buttons: LookItem.box(716, 622, 508, 88),
          LookSlot.lock: LookItem.box(1176, 726, 48, 48),
        },
        LookForm.computer: {
          LookSlot.date: LookItem.box(72, 80, 300, 40, size: 32),
          LookSlot.clock: LookItem.box(72, 140, 900, 248),
          LookSlot.cover: LookItem.spot(420, 640, 480, -6),
          LookSlot.title: LookItem.box(800, 630, 576, 100, size: 54),
        },
      },
      cut: _smallButtons,
      stickers: const {
        LookForm.phone: [
          LookSticker(
            id: 's1',
            picture: 'asset:plant',
            at: LookItem.spot(316, 254, 150),
            style: StickerStyle.plain,
          ),
          LookSticker(
            id: 's2',
            words: 'Slow morning',
            at: LookItem.spot(110, 526, 170, -4),
            style: StickerStyle.label,
          ),
        ],
        LookForm.tablet: [
          LookSticker(
            id: 's1',
            picture: 'asset:plant',
            at: LookItem.spot(1000, 226, 250),
            style: StickerStyle.plain,
          ),
          LookSticker(
            id: 's2',
            words: 'Slow morning',
            at: LookItem.spot(250, 716, 250, -3),
            style: StickerStyle.label,
          ),
        ],
        LookForm.computer: [
          LookSticker(
            id: 's1',
            picture: 'asset:plant',
            at: LookItem.spot(1090, 330, 400),
            style: StickerStyle.plain,
          ),
          LookSticker(
            id: 's2',
            words: 'Slow morning',
            at: LookItem.spot(280, 830, 300, -3),
            style: StickerStyle.label,
          ),
        ],
      },
    ),
  ),
];
