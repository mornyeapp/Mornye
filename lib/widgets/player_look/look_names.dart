import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';

/// What the players and the choices for them are called.
extension LookNames on AppLocalizations {
  String _ready(String id) => switch (id) {
    'turntable' => playerLookNameTurntable,
    'giant' => playerLookNameGiant,
    'record' => playerLookNameRecord,
    'window' => playerLookNameWindow,
    'mixtape' => playerLookNameMixtape,
    'desk' => playerLookNameDesk,
    'panel' => playerLookNamePanel,
    'queue' => playerLookNameQueue,
    'side' => playerLookNameSide,
    'ring' => playerLookNameRing,
    'lyrics' => sectionLyrics,
    _ => playerLookNameClassic,
  };

  String lookName(PlayerLook look) =>
      look.name ??
      (look.ready
          ? _ready(look.id)
          : look.number > 1
          ? playerLookMineNumber(_ready(look.base!), look.number)
          : playerLookMine(_ready(look.base!)));

  String lookAbout(PlayerLook look) => !look.ready
      ? switch (look.by) {
          null => playerLookMadeByYou,
          '' => playerLookFromFile,
          final by => playerLookMadeBy(by),
        }
      : switch (look.id) {
          'turntable' => playerLookAboutTurntable,
          'giant' => playerLookAboutGiant,
          'record' => playerLookAboutRecord,
          'window' => playerLookAboutWindow,
          'mixtape' => playerLookAboutMixtape,
          'desk' => playerLookAboutDesk,
          'panel' => playerLookAboutPanel,
          'queue' => playerLookAboutQueue,
          'side' => playerLookAboutSide,
          'ring' => playerLookAboutRing,
          'lyrics' => playerLookAboutLyrics,
          _ => playerLookAboutClassic,
        };

  String lookLayoutName(LookLayout layout) => switch (layout) {
    LookLayout.classic => playerLookNameClassic,
    LookLayout.panel => playerLookNamePanel,
    LookLayout.queue => playerLookNameQueue,
    LookLayout.large => playerLookLarge,
    LookLayout.side => playerLookNameSide,
    LookLayout.free => playerLookLayoutFree,
  };

  String lookArtName(LookArt art) => switch (art) {
    LookArt.cover => playerLookTabCover,
    LookArt.record => playerLookNameRecord,
    LookArt.deck => playerLookNameTurntable,
    LookArt.disc => playerLookArtVinyl,
    LookArt.cd => playerLookArtCd,
    LookArt.tape => playerLookArtCassette,
    LookArt.words => sectionLyrics,
  };

  String lookFinishName(LookFinish finish) => switch (finish) {
    LookFinish.soft => playerLookSoft,
    LookFinish.sharp => playerLookSharp,
    LookFinish.print => playerLookPrint,
    LookFinish.black => playerLookBlack,
    LookFinish.color || LookFinish.tapeColor => playerLookColored,
    LookFinish.clear || LookFinish.tapeClear => playerLookClear,
    LookFinish.picture => playerLookPicture,
    LookFinish.printed => playerLookPrinted,
    LookFinish.silver => playerLookSilver,
    LookFinish.tapeDark => playerLookDark,
    LookFinish.tapeCream => playerLookCream,
    LookFinish.wordsLeft => playerLookLeft,
    LookFinish.wordsMiddle => playerLookCenter,
  };

  String lookTitleName(LookTitle title) => switch (title) {
    LookTitle.plain => playerLookPlain,
    LookTitle.light => playerLookLight,
    LookTitle.heavy => playerLookHeavy,
    LookTitle.round => playerLookRound,
  };

  String lookLineName(LookLine line) => switch (line) {
    LookLine.wave => playerLookWave,
    LookLine.straight => playerLookStraight,
    LookLine.bar => playerLookBar,
    LookLine.sound => playerLookSound,
  };

  String lookPathName(LookPath path) => switch (path) {
    LookPath.line => playerLookPathLine,
    LookPath.circle => playerLookPathCircle,
    LookPath.arc => playerLookPathArc,
    LookPath.edge => playerLookPathEdge,
  };

  String lookButtonsName(LookButtons buttons) => switch (buttons) {
    LookButtons.soft => playerLookSoft,
    LookButtons.round => playerLookRound,
    LookButtons.joined => playerLookJoined,
    LookButtons.plain => playerLookPlain,
  };

  String lookColorName(LookColor color) => switch (color) {
    LookColor.cover => playerLookColorCover,
    LookColor.strong => playerLookColorStrong,
    LookColor.app => playerLookColorApp,
    LookColor.neutral => playerLookColorNeutral,
    LookColor.picture => playerLookColorPicture,
  };

  String lookStickerStyleName(StickerStyle style) => switch (style) {
    StickerStyle.plain => playerLookPlain,
    StickerStyle.sticker => playerLookSticker,
    StickerStyle.print => playerLookPrint,
    StickerStyle.tape => playerLookTaped,
    StickerStyle.label => playerLookLabel,
    StickerStyle.paper => playerLookPaper,
  };

  String lookSlotName(String slot) => switch (slot) {
    LookSlot.cover => playerLookTabCover,
    LookSlot.title => playerLookTabTitle,
    LookSlot.line => playerLookTabTimeline,
    LookSlot.buttons => playerLookTabButtons,
    LookSlot.parts => playerLookPartSmallButtons,
    LookSlot.volume => playerLookPartVolume,
    LookSlot.lyric => playerLookPartLyricLine,
    _ => playerLookPartNextSong,
  };
}
