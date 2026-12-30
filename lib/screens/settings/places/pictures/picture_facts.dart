import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show Color, ThemeMode;
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/models/playback_output.dart';
import 'package:mornye/models/player_look.dart' show PlayerLook;
import 'package:mornye/models/settings.dart' show StartupTab;
import 'package:mornye/models/theme_settings.dart' show AccentPalette;
import 'package:mornye/providers/theme_provider.dart' show DynamicColorSchemes;
import 'package:mornye/screens/settings/places/pictures/picture_words.dart';

export 'package:mornye/screens/settings/places/pictures/picture_facts_provider.dart'
    show pictureFactsProvider;
export 'package:mornye/screens/settings/places/pictures/picture_words.dart';

/// A song of the person's Library that the pictures name.
@immutable
class PictureSong {
  const PictureSong({
    required this.title,
    required this.artist,
    this.album = '',
  });

  final String title;
  final String artist;
  final String album;

  @override
  bool operator ==(Object other) =>
      other is PictureSong &&
      other.title == title &&
      other.artist == artist &&
      other.album == album;

  @override
  int get hashCode => Object.hash(title, artist, album);
}

/// Something in the person's own order, such as an extension.
@immutable
class PictureSource {
  const PictureSource(this.id, this.name);

  final String id;
  final String name;

  /// The letter its shape carries.
  String get letter =>
      name.isEmpty ? '' : String.fromCharCode(name.runes.first).toUpperCase();

  @override
  bool operator ==(Object other) =>
      other is PictureSource && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

/// Where a download goes and what it is called there. [title], [artist],
/// [album] and [playlist] stand for the words of the song that is shown.
@immutable
class PictureFiles {
  const PictureFiles({
    this.folders = const ['Mornye'],
    this.name = '$title.flac',
    this.folderCover = false,
  });

  // Plain letters, which the naming rules leave as they are.
  static const title = 'mornyesongtitle';
  static const artist = 'mornyesongartist';
  static const album = 'mornyesongalbum';
  static const playlist = 'mornyeplaylist';

  /// The folders from the download folder down.
  final List<String> folders;
  final String name;

  /// Whether the album's folder gets a picture of its own.
  final bool folderCover;

  @override
  bool operator ==(Object other) =>
      other is PictureFiles &&
      listEquals(other.folders, folders) &&
      other.name == name &&
      other.folderCover == folderCover;

  @override
  int get hashCode => Object.hash(Object.hashAll(folders), name, folderCover);
}

/// What takes up room, in bytes. The page measures it; [songs] is null where
/// it is not known.
@immutable
class PictureStorage {
  const PictureStorage({
    this.songs,
    this.temporary = 0,
    this.covers = 0,
    this.movingCovers = 0,
    this.analysis = 0,
  });

  final int? songs;
  final int temporary;
  final int covers;
  final int movingCovers;
  final int analysis;

  /// What can be cleared, in the order the picture draws it.
  List<int> get clearable => [temporary, covers, movingCovers, analysis];

  @override
  bool operator ==(Object other) =>
      other is PictureStorage &&
      other.songs == songs &&
      listEquals(other.clearable, clearable);

  @override
  int get hashCode => Object.hash(songs, Object.hashAll(clearable));
}

/// How good a download is, told apart as the quality picture draws it.
enum PictureQuality { small, cd, hiRes }

/// The accounts that hear about what is playing.
typedef PictureAccounts = ({
  bool lastfm,
  bool librefm,
  bool listenBrainz,
  bool discord,
});

/// Everything the pictures of Settings read: how things are set now.
@immutable
class PictureFacts {
  const PictureFacts({
    this.words = const PictureWords(),
    this.songs = const [],
    this.songCount,
    this.scanning = false,
    this.themeMode = ThemeMode.system,
    this.seed = const Color(0xFF1DB954),
    this.palette = AccentPalette.calm,
    this.wallpaper,
    this.pureBlack = false,
    this.softLight = false,
    this.libraryGrid = true,
    this.interfaceScale = 1,
    this.hideStatusBar = false,
    this.animationSpeed = 1,
    this.snow = false,
    this.fullScreenCover = true,
    this.coverSize = 1,
    this.coverFade = .45,
    this.coverWhole = false,
    this.movingBackground = false,
    this.player,
    this.playerArt = 0,
    this.playerStaysOpen = false,
    this.equalizer = const [],
    this.speed = 1,
    this.pitch = 0,
    this.sameLoudness = false,
    this.spatial = false,
    this.gapless = true,
    this.mix = 0,
    this.autoplay = false,
    this.skipBack = 15,
    this.skipForward = 30,
    this.headphonesResume = false,
    this.haptics = false,
    this.hasDirectOutput = true,
    this.output = PlaybackOutput.automatic,
    this.usbDac = false,
    this.outputRefused = false,
    this.songRate,
    this.sentRate,
    this.dacLevel = .47,
    this.lyricsScale = 1,
    this.lyricsOffset = 0,
    this.lyricLine = false,
    this.lockScreenLyrics = false,
    this.romanize = false,
    this.romanizedFirst = false,
    this.translate = false,
    this.translateTo = 'en',
    this.lyricsSources = const [],
    this.servers = 0,
    this.devices = 0,
    this.deviceConnected = false,
    this.deviceIsPhone = false,
    this.hasSpoken = false,
    this.looksForEpisodes = false,
    this.downloadsEpisodes = false,
    this.newEpisodes = 0,
    this.quality = PictureQuality.cd,
    this.format = 'FLAC 16-bit',
    this.songMegabytes = 34,
    this.downloadsAtOnce = 1,
    this.extensions = const [],
    this.fallback = true,
    this.files = const PictureFiles(),
    this.writesTags = true,
    this.tagCoverSize = 0,
    this.skippedTags = const [],
    this.storage,
    this.startTab = StartupTab.home,
    this.radioTab = false,
    this.extensionTab = true,
    this.outside = const OutsideLook(),
    this.lockPlayer = const LockPlayerLook(),
    this.lockPlayerIsMornye = false,
    this.lockLook,
    this.backupOn = false,
    this.backupRunning = false,
    this.backupFailed = false,
    this.lastBackup,
    this.accounts = (
      lastfm: false,
      librefm: false,
      listenBrainz: false,
      discord: false,
    ),
    this.version = '',
  });

  final PictureWords words;

  /// Up to sixteen songs of different albums, the newest first.
  final List<PictureSong> songs;

  /// The songs in the Library, null until they are counted.
  final int? songCount;
  final bool scanning;

  // Appearance.
  final ThemeMode themeMode;
  final Color seed;
  final AccentPalette palette;

  /// The wallpaper's colours while the app follows them.
  final DynamicColorSchemes? wallpaper;
  final bool pureBlack;
  final bool softLight;
  final bool libraryGrid;
  final double interfaceScale;
  final bool hideStatusBar;
  final double animationSpeed;
  final bool snow;
  final bool fullScreenCover;
  final double coverSize;

  /// The share of a full screen cover that fades.
  final double coverFade;

  /// Whether a full screen cover keeps its sides.
  final bool coverWhole;
  final bool movingBackground;

  /// The player in use where it is not the classic one.
  final PlayerLook? player;

  /// Counts the pictures and textures of [player] and [lockLook] that have
  /// come in.
  final int playerArt;

  /// A computer's player that stays open at the bottom.
  final bool playerStaysOpen;

  // Playback.

  /// The gain of [equalizerPoints] frequencies in dB, the lowest first; empty
  /// while nothing shapes the sound.
  final List<double> equalizer;
  static const equalizerPoints = 12;

  final double speed;
  final double pitch;
  final bool sameLoudness;
  final bool spatial;
  final bool gapless;

  /// How much two songs are mixed, 0 not at all to 1.
  final double mix;
  final bool autoplay;
  final int skipBack;
  final int skipForward;
  final bool headphonesResume;
  final bool haptics;

  /// Whether this device can send a song past the system's mixer, and what
  /// it plays through.
  final bool hasDirectOutput;
  final PlaybackOutput output;

  /// A USB DAC is attached.
  final bool usbDac;

  /// The last song could not go out the chosen way, or that way passes the
  /// system's mixer.
  final bool outputRefused;

  /// The sample rate of the song that plays unchanged and the one its output
  /// takes, in Hz.
  final int? songRate;
  final int? sentRate;

  /// How far up the DAC's own volume is, 0 to 1.
  final double dacLevel;

  /// The chosen way out needs a DAC that is not there.
  bool get outputWaits => output.isUsb && !usbDac;

  /// Songs come out as they are in the file.
  bool get outputUnchanged =>
      output != PlaybackOutput.automatic && !outputWaits && !outputRefused;

  // Lyrics.
  final double lyricsScale;

  /// How much later the lines come, in seconds.
  final double lyricsOffset;
  final bool lyricLine;
  final bool lockScreenLyrics;
  final bool romanize;
  final bool romanizedFirst;
  final bool translate;

  /// The language code lyrics are translated to.
  final String translateTo;
  final List<PictureSource> lyricsSources;

  // Library.
  final int servers;
  final int devices;
  final bool deviceConnected;
  final bool deviceIsPhone;

  /// Whether a show is followed or a book is there.
  final bool hasSpoken;
  final bool looksForEpisodes;
  final bool downloadsEpisodes;
  final int newEpisodes;

  // Downloads.
  final PictureQuality quality;
  final String format;

  /// About how much a song of four minutes takes.
  final int songMegabytes;
  final int downloadsAtOnce;

  /// The extensions a download asks, in their order.
  final List<PictureSource> extensions;
  final bool fallback;
  final PictureFiles files;
  final bool writesTags;

  /// The longest side of the cover in a file; 0 keeps the original.
  final int tagCoverSize;

  /// The keys of the tags left out.
  final List<String> skippedTags;

  // The app.
  final PictureStorage? storage;
  final StartupTab startTab;
  final bool radioTab;
  final bool extensionTab;

  /// The notifications and widgets.
  final OutsideLook outside;
  final LockPlayerLook lockPlayer;
  final bool lockPlayerIsMornye;

  /// The lock screen in use where it is not one of the app's own three.
  final PlayerLook? lockLook;
  final bool backupOn;
  final bool backupRunning;
  final bool backupFailed;
  final DateTime? lastBackup;
  final PictureAccounts accounts;
  final String version;

  /// These facts with what only a page knows.
  PictureFacts copyWith({PictureWords? words, PictureStorage? storage}) =>
      PictureFacts(
        words: words ?? this.words,
        songs: songs,
        songCount: songCount,
        scanning: scanning,
        themeMode: themeMode,
        seed: seed,
        palette: palette,
        wallpaper: wallpaper,
        pureBlack: pureBlack,
        softLight: softLight,
        libraryGrid: libraryGrid,
        interfaceScale: interfaceScale,
        hideStatusBar: hideStatusBar,
        animationSpeed: animationSpeed,
        snow: snow,
        fullScreenCover: fullScreenCover,
        coverSize: coverSize,
        coverFade: coverFade,
        coverWhole: coverWhole,
        movingBackground: movingBackground,
        player: player,
        playerArt: playerArt,
        playerStaysOpen: playerStaysOpen,
        equalizer: equalizer,
        speed: speed,
        pitch: pitch,
        sameLoudness: sameLoudness,
        spatial: spatial,
        gapless: gapless,
        mix: mix,
        autoplay: autoplay,
        skipBack: skipBack,
        skipForward: skipForward,
        headphonesResume: headphonesResume,
        haptics: haptics,
        hasDirectOutput: hasDirectOutput,
        output: output,
        usbDac: usbDac,
        outputRefused: outputRefused,
        songRate: songRate,
        sentRate: sentRate,
        dacLevel: dacLevel,
        lyricsScale: lyricsScale,
        lyricsOffset: lyricsOffset,
        lyricLine: lyricLine,
        lockScreenLyrics: lockScreenLyrics,
        romanize: romanize,
        romanizedFirst: romanizedFirst,
        translate: translate,
        translateTo: translateTo,
        lyricsSources: lyricsSources,
        servers: servers,
        devices: devices,
        deviceConnected: deviceConnected,
        deviceIsPhone: deviceIsPhone,
        hasSpoken: hasSpoken,
        looksForEpisodes: looksForEpisodes,
        downloadsEpisodes: downloadsEpisodes,
        newEpisodes: newEpisodes,
        quality: quality,
        format: format,
        songMegabytes: songMegabytes,
        downloadsAtOnce: downloadsAtOnce,
        extensions: extensions,
        fallback: fallback,
        files: files,
        writesTags: writesTags,
        tagCoverSize: tagCoverSize,
        skippedTags: skippedTags,
        storage: storage ?? this.storage,
        startTab: startTab,
        radioTab: radioTab,
        extensionTab: extensionTab,
        outside: outside,
        lockPlayer: lockPlayer,
        lockPlayerIsMornye: lockPlayerIsMornye,
        lockLook: lockLook,
        backupOn: backupOn,
        backupRunning: backupRunning,
        backupFailed: backupFailed,
        lastBackup: lastBackup,
        accounts: accounts,
        version: version,
      );

  List<Object?> get _values => [
    words,
    songCount,
    scanning,
    themeMode,
    seed,
    palette,
    wallpaper,
    pureBlack,
    softLight,
    libraryGrid,
    interfaceScale,
    hideStatusBar,
    animationSpeed,
    snow,
    fullScreenCover,
    coverSize,
    coverFade,
    coverWhole,
    movingBackground,
    player,
    playerArt,
    playerStaysOpen,
    speed,
    pitch,
    sameLoudness,
    spatial,
    gapless,
    mix,
    autoplay,
    skipBack,
    skipForward,
    headphonesResume,
    haptics,
    hasDirectOutput,
    output,
    usbDac,
    outputRefused,
    songRate,
    sentRate,
    dacLevel,
    lyricsScale,
    lyricsOffset,
    lyricLine,
    lockScreenLyrics,
    romanize,
    romanizedFirst,
    translate,
    translateTo,
    servers,
    devices,
    deviceConnected,
    deviceIsPhone,
    hasSpoken,
    looksForEpisodes,
    downloadsEpisodes,
    newEpisodes,
    quality,
    format,
    songMegabytes,
    downloadsAtOnce,
    fallback,
    files,
    writesTags,
    tagCoverSize,
    storage,
    startTab,
    radioTab,
    extensionTab,
    outside,
    lockPlayer,
    lockPlayerIsMornye,
    lockLook,
    backupOn,
    backupRunning,
    backupFailed,
    lastBackup,
    accounts,
    version,
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PictureFacts &&
          listEquals(other._values, _values) &&
          listEquals(other.songs, songs) &&
          listEquals(other.equalizer, equalizer) &&
          listEquals(other.lyricsSources, lyricsSources) &&
          listEquals(other.extensions, extensions) &&
          listEquals(other.skippedTags, skippedTags);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(_values),
    Object.hashAll(songs),
    Object.hashAll(equalizer),
    Object.hashAll(lyricsSources),
    Object.hashAll(extensions),
    Object.hashAll(skippedTags),
  );
}
