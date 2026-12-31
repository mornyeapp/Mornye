import 'package:mornye/models/player_look.dart';

/// The pictures that come with the app, by the id a look holds.
const readyLookPictures = [
  'asset:rain',
  'asset:train',
  'asset:dawn',
  'asset:snow',
  'asset:plant',
  'asset:mug',
  'asset:moon',
  'asset:toy',
];

/// Where a part of [LookLayout.free] stands until it is moved.
const lookStart = <LookForm, Map<String, LookItem>>{
  LookForm.phone: {
    LookSlot.cover: LookItem.spot(206, 330, 364),
    LookSlot.title: LookItem.box(24, 566, 364, 70, size: 36),
    LookSlot.line: LookItem.box(24, 664, 364, 44),
    LookSlot.buttons: LookItem.box(24, 736, 364, 88),
    LookSlot.parts: LookItem.box(24, 838, 364, 48),
    LookSlot.volume: LookItem.box(24, 520, 364, 44),
    LookSlot.lyric: LookItem.box(24, 104, 364, 120),
    LookSlot.next: LookItem.box(20, 104, 372, 60),
  },
  LookForm.tablet: {
    LookSlot.cover: LookItem.spot(332, 424, 568),
    LookSlot.title: LookItem.box(656, 270, 576, 90, size: 50),
    LookSlot.line: LookItem.box(656, 396, 576, 44),
    LookSlot.buttons: LookItem.box(656, 480, 576, 92),
    LookSlot.parts: LookItem.box(656, 592, 576, 52),
    LookSlot.volume: LookItem.box(656, 656, 576, 44),
    LookSlot.lyric: LookItem.box(656, 110, 576, 140),
    LookSlot.next: LookItem.box(652, 706, 584, 60),
  },
  LookForm.computer: {
    LookSlot.cover: LookItem.spot(410, 462, 700),
    LookSlot.title: LookItem.box(808, 274, 568, 96, size: 54),
    LookSlot.line: LookItem.box(808, 410, 568, 44),
    LookSlot.buttons: LookItem.box(808, 494, 568, 92),
    LookSlot.parts: LookItem.box(808, 606, 568, 52),
    LookSlot.volume: LookItem.box(808, 672, 568, 44),
    LookSlot.lyric: LookItem.box(808, 104, 568, 150),
    LookSlot.next: LookItem.box(804, 740, 576, 60),
  },
};

Map<LookForm, LookPage> _pages({
  Set<LookPart> add = const {},
  Set<LookPart> cut = const {},
  Map<LookForm, Map<String, LookItem>> items = const {},
  Map<LookForm, List<LookSticker>> stickers = const {},
}) => {
  for (final form in LookForm.values)
    form: LookPage(
      parts: {...PlayerLook.baseParts(form), ...add}..removeAll(cut),
      items: {
        if (items[form] case final own?) ...{...lookStart[form]!, ...own},
      },
      stickers: stickers[form] ?? const [],
    ),
};

const _bare = {
  LookPart.volume,
  LookPart.nextSong,
  LookPart.speed,
  LookPart.gain,
};

/// A player with nothing but its play buttons on [form]. The other forms have
/// the usual parts until they are changed as well.
PlayerLook blankPlayerLook(LookForm form) => PlayerLook(
  id: PlayerLook.blankId,
  layout: LookLayout.free,
  pages: {form: LookPage(parts: const {}, items: lookStart[form]!)},
);

/// The players that come with the app, the classic one first.
final List<PlayerLook> readyPlayerLooks = [
  PlayerLook(id: PlayerLook.classicId, pages: _pages()),
  PlayerLook(
    id: 'turntable',
    art: LookArt.deck,
    title: LookTitle.heavy,
    line: LookLine.straight,
    buttons: LookButtons.round,
    color: LookColor.strong,
    pages: _pages(),
  ),
  PlayerLook(
    id: 'ring',
    art: LookArt.disc,
    finishes: const {LookArt.disc: LookFinish.picture},
    title: LookTitle.light,
    path: LookPath.circle,
    buttons: LookButtons.joined,
    pages: _pages(),
  ),
  PlayerLook(
    id: 'giant',
    layout: LookLayout.free,
    art: LookArt.disc,
    title: LookTitle.heavy,
    line: LookLine.straight,
    color: LookColor.strong,
    pages: _pages(
      cut: _bare,
      items: const {
        LookForm.phone: {
          LookSlot.cover: LookItem.spot(96, 652, 690),
          LookSlot.title: LookItem.box(24, 104, 364, 100, size: 54),
          LookSlot.line: LookItem.box(24, 224, 364, 44),
          LookSlot.buttons: LookItem.box(312, 432, 84, 372),
          LookSlot.parts: LookItem.box(24, 838, 268, 48),
        },
        LookForm.tablet: {
          LookSlot.cover: LookItem.spot(310, 560, 960),
          LookSlot.title: LookItem.box(780, 104, 452, 150, size: 72),
          LookSlot.line: LookItem.box(780, 344, 292, 44),
          LookSlot.buttons: LookItem.box(1112, 336, 120, 420),
          LookSlot.parts: LookItem.box(780, 700, 292, 52),
        },
        LookForm.computer: {
          LookSlot.cover: LookItem.spot(380, 640, 1100),
          LookSlot.title: LookItem.box(916, 96, 468, 160, size: 84),
          LookSlot.line: LookItem.box(916, 392, 296, 44),
          LookSlot.buttons: LookItem.box(1252, 372, 132, 480),
          LookSlot.parts: LookItem.box(916, 796, 296, 52),
        },
      },
    ),
  ),
  PlayerLook(
    id: 'record',
    art: LookArt.record,
    title: LookTitle.light,
    line: LookLine.sound,
    buttons: LookButtons.plain,
    pages: _pages(add: {LookPart.lyricLine}),
  ),
  PlayerLook(
    id: 'window',
    layout: LookLayout.free,
    art: LookArt.record,
    finishes: const {LookArt.disc: LookFinish.clear},
    title: LookTitle.round,
    buttons: LookButtons.round,
    color: LookColor.picture,
    background: const LookBackground(picture: 'asset:rain', fade: .16),
    pages: _pages(
      cut: _bare,
      items: const {
        LookForm.phone: {
          LookSlot.cover: LookItem.spot(206, 300, 352),
          LookSlot.title: LookItem.box(24, 566, 364, 70, size: 40),
          LookSlot.line: LookItem.box(24, 668, 364, 44),
          LookSlot.buttons: LookItem.box(24, 742, 364, 84),
        },
        LookForm.tablet: {
          LookSlot.cover: LookItem.spot(352, 400, 580),
          LookSlot.title: LookItem.box(720, 236, 512, 90, size: 60),
          LookSlot.line: LookItem.box(720, 420, 512, 44),
          LookSlot.buttons: LookItem.box(720, 504, 512, 92),
          LookSlot.parts: LookItem.box(720, 616, 512, 52),
        },
        LookForm.computer: {
          LookSlot.cover: LookItem.spot(420, 456, 700),
          LookSlot.title: LookItem.box(860, 270, 516, 96, size: 66),
          LookSlot.line: LookItem.box(860, 470, 516, 44),
          LookSlot.buttons: LookItem.box(860, 556, 516, 92),
          LookSlot.parts: LookItem.box(860, 668, 516, 52),
        },
      },
    ),
  ),
  PlayerLook(
    id: 'mixtape',
    layout: LookLayout.large,
    art: LookArt.tape,
    title: LookTitle.heavy,
    line: LookLine.bar,
    buttons: LookButtons.joined,
    color: LookColor.strong,
    pages: _pages(cut: {LookPart.gain, LookPart.speed}),
  ),
  PlayerLook(
    id: 'desk',
    layout: LookLayout.free,
    art: LookArt.tape,
    finishes: const {LookArt.tape: LookFinish.tapeCream},
    title: LookTitle.heavy,
    line: LookLine.straight,
    buttons: LookButtons.joined,
    color: LookColor.picture,
    background: const LookBackground(
      picture: 'asset:snow',
      zoom: 1.25,
      dx: .2,
      dy: .5,
      fade: .3,
      blur: .5,
    ),
    pages: _pages(
      cut: {..._bare, LookPart.repeat},
      items: const {
        LookForm.phone: {
          LookSlot.cover: LookItem.spot(214, 400, 330, -6),
          LookSlot.title: LookItem.box(24, 556, 364, 70, size: 40),
          LookSlot.line: LookItem.box(24, 662, 364, 44),
          LookSlot.buttons: LookItem.box(24, 738, 364, 84),
          LookSlot.parts: LookItem.box(24, 838, 364, 48),
        },
        LookForm.tablet: {
          LookSlot.cover: LookItem.spot(360, 470, 560, -6),
          LookSlot.title: LookItem.box(720, 296, 512, 90, size: 58),
          LookSlot.line: LookItem.box(720, 440, 512, 44),
          LookSlot.buttons: LookItem.box(720, 524, 512, 92),
          LookSlot.parts: LookItem.box(720, 640, 512, 52),
        },
        LookForm.computer: {
          LookSlot.cover: LookItem.spot(430, 540, 660, -6),
          LookSlot.title: LookItem.box(860, 330, 516, 96, size: 64),
          LookSlot.line: LookItem.box(860, 490, 516, 44),
          LookSlot.buttons: LookItem.box(860, 576, 516, 92),
          LookSlot.parts: LookItem.box(860, 690, 516, 52),
        },
      },
      stickers: const {
        LookForm.phone: [
          LookSticker(
            id: 's1',
            picture: 'asset:dawn',
            at: LookItem.spot(120, 206, 176, -7),
            style: StickerStyle.tape,
            front: false,
          ),
          LookSticker(
            id: 's2',
            picture: 'asset:plant',
            at: LookItem.spot(344, 262, 132, 6),
            style: StickerStyle.sticker,
          ),
          LookSticker(
            id: 's3',
            words: 'Side A',
            at: LookItem.spot(300, 506, 116, 4),
            style: StickerStyle.label,
          ),
        ],
        LookForm.tablet: [
          LookSticker(
            id: 's1',
            picture: 'asset:dawn',
            at: LookItem.spot(210, 236, 260, -7),
            style: StickerStyle.tape,
            front: false,
          ),
          LookSticker(
            id: 's2',
            picture: 'asset:plant',
            at: LookItem.spot(580, 262, 210, 6),
            style: StickerStyle.sticker,
          ),
          LookSticker(
            id: 's3',
            words: 'Side A',
            at: LookItem.spot(530, 678, 180, 4),
            style: StickerStyle.label,
          ),
        ],
        LookForm.computer: [
          LookSticker(
            id: 's1',
            picture: 'asset:dawn',
            at: LookItem.spot(250, 262, 310, -7),
            style: StickerStyle.tape,
            front: false,
          ),
          LookSticker(
            id: 's2',
            picture: 'asset:plant',
            at: LookItem.spot(700, 290, 250, 6),
            style: StickerStyle.sticker,
          ),
          LookSticker(
            id: 's3',
            words: 'Side A',
            at: LookItem.spot(640, 790, 210, 4),
            style: StickerStyle.label,
          ),
        ],
      },
    ),
  ),
  PlayerLook(id: 'panel', layout: LookLayout.panel, pages: _pages()),
  PlayerLook(
    id: 'queue',
    layout: LookLayout.queue,
    art: LookArt.cd,
    title: LookTitle.round,
    buttons: LookButtons.round,
    pages: _pages(),
  ),
  PlayerLook(
    id: 'side',
    layout: LookLayout.side,
    pages: _pages(add: {LookPart.lyricLine, LookPart.nextSong}),
  ),
  PlayerLook(
    id: 'lyrics',
    art: LookArt.words,
    title: LookTitle.heavy,
    line: LookLine.straight,
    buttons: LookButtons.joined,
    color: LookColor.neutral,
    pages: _pages(),
  ),
];
