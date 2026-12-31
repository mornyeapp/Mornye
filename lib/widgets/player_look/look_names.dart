import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// What the players, the lock screens and the choices for them are called.
extension LookNames on AppLocalizations {
  String _ready(String id) => switch (id) {
    'clock' => lockPlayerLookClock,
    'cover' => lockPlayerLookCover,
    'dial' => lockLookNameDial,
    'bedside' => lockLookNameBedside,
    'tubes' => lockLookFaceTubes,
    'fill' => lockLookNameFill,
    'board' => lockLookNameBoard,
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

  /// What one started from an empty page is called, and that page.
  String _blank(PlayerLook look) {
    final made = !look.ready;
    final name = !look.isLock
        ? made
              ? playerLookOwn
              : playerLookNew
        : isDesktopPlatform
        ? made
              ? lockLookOwnIdle
              : lockLookNewIdle
        : made
        ? lockLookOwn
        : lockLookNew;
    return look.number > 1 ? '$name ${look.number}' : name;
  }

  String lookName(PlayerLook look) {
    if (look.name case final name?) return name;
    if (look.fromBlank) return _blank(look);
    final ready = _ready(look.base ?? look.id);
    if (look.ready) return ready;
    return look.number > 1
        ? playerLookMineNumber(ready, look.number)
        : playerLookMine(ready);
  }

  String lookAbout(PlayerLook look) => !look.ready
      ? switch (look.by) {
          null => playerLookMadeByYou,
          '' => playerLookFromFile,
          final by => playerLookMadeBy(by),
        }
      : look.fromBlank
      ? playerLookNewAbout
      : look.isLock
      ? _lockAbout(look.id)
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

  String _lockAbout(String id) => switch (id) {
    'cover' => lockLookAboutCover,
    'lyrics' => lockLookAboutLyrics,
    'record' => lockLookAboutRecord,
    'window' => lockLookAboutWindow,
    'dial' => lockLookAboutDial,
    'bedside' => lockLookAboutBedside,
    'tubes' => lockLookAboutTubes,
    'fill' => lockLookAboutFill,
    'board' => lockLookAboutBoard,
    'desk' => lockLookAboutDesk,
    _ => lockLookAboutClock,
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

  String lookFaceName(LookFace face) => switch (face) {
    LookFace.round => playerLookRound,
    LookFace.tall => lockLookFaceTall,
    LookFace.flip => lockLookFaceFlip,
    LookFace.tubes => lockLookFaceTubes,
    LookFace.dots => lockLookFaceDots,
    LookFace.hands => lockLookFaceHands,
  };

  String lookFillName(LookFill fill) => switch (fill) {
    LookFill.color => playerLookTabColor,
    LookFill.plain => playerLookPlain,
    LookFill.cover => playerLookTabCover,
    LookFill.song => recentTypeSong,
  };

  String lookCardName(LookCard card) => switch (card) {
    LookCard.dark => playerLookDark,
    LookCard.light => lyricsShareBackgroundLight,
    LookCard.color => playerLookColored,
  };

  String lookGlowName(LookGlow glow) => switch (glow) {
    LookGlow.warm => lockLookWarm,
    LookGlow.color => playerLookColored,
  };

  String lookDialName(LookDial dial) => switch (dial) {
    LookDial.marks => lockLookDialMarks,
    LookDial.numbers => lockLookDialNumbers,
    LookDial.only => lockLookDialOnly,
  };

  String lookFlowName(LookFlow flow) => switch (flow) {
    LookFlow.row => lockLookOneLine,
    LookFlow.two => lockLookTwoLines,
    LookFlow.column => playerLookStanding,
  };

  String lookDateName(LookDate date) => switch (date) {
    LookDate.long => lockLookDateLong,
    LookDate.short => lockLookDateShort,
    LookDate.sheet => lockLookDateSheet,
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
    LookSlot.clock => lockPlayerLookClock,
    LookSlot.date => editMetadataFieldDate,
    LookSlot.lock => lockPlayerUnlock,
    _ => playerLookPartNextSong,
  };
}
