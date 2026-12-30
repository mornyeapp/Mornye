import 'package:flutter/foundation.dart' show listEquals;
import 'package:json_annotation/json_annotation.dart';
import 'package:mornye/models/animation_choice.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/automix_options.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/library_layout.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/metadata_separators.dart';
import 'package:mornye/models/output_tuning.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/utils/artist_utils.dart';

part 'settings.g.dart';

enum StartupTab { home, search, library, radio }

enum BorderlessTitleBarAutoHide { never, nowPlaying, always }

enum DesktopCloseBehavior { quit, whileActive, always }

enum LockScreenLyricsPreference { original, romanization, translation }

/// A saved Home layout, or the shipped one when there is none to read.
HomeLayout homeLayoutFromJson(Object? value) => value is Map
    ? HomeLayout.fromJson(Map<String, dynamic>.from(value))
    : const HomeLayout();

/// The saved look outside the app, or the shipped one.
OutsideLook outsideLookFromJson(Object? value) => value is Map
    ? OutsideLook.fromJson(Map<String, dynamic>.from(value))
    : const OutsideLook();

/// The saved lock screen player, or the shipped one, which is off.
LockPlayerLook lockPlayerFromJson(Object? value) => value is Map
    ? LockPlayerLook.fromJson(Map<String, dynamic>.from(value))
    : const LockPlayerLook();

/// A saved Library overview layout, or the shipped one.
LibraryLayout libraryLayoutFromJson(Object? value) => value is Map
    ? LibraryLayout.fromJson(Map<String, dynamic>.from(value))
    : const LibraryLayout();

/// 'default' (a card) or 'fullscreen' once chosen, else empty for the app
/// style's own ([AppSettings.playerCoverStyleFor]).
String playerCoverStyleFromJson(Object? value) =>
    value == 'default' || value == 'fullscreen' ? value as String : '';

/// How far up a full screen cover its fade reaches: 'short', 'medium' or
/// 'long'.
String playerCoverFadeFromJson(Object? value) =>
    value == 'short' || value == 'long' ? value as String : 'medium';

/// Smallest and largest Cover size, as a share of the room the player's
/// card cover has.
const double minPlayerCoverSize = 0.5;
const double maxPlayerCoverSize = 1;

double playerCoverSizeFromJson(Object? value) => value is num && value.isFinite
    ? value.toDouble().clamp(minPlayerCoverSize, maxPlayerCoverSize)
    : 1;

/// Where a full screen cover starts to fade, as a share of its height, when
/// it starts at [medium] for the medium [fade].
double playerCoverFadeStart(double medium, String fade) =>
    1 -
    (1 - medium) *
        switch (fade) {
          'short' => 0.65,
          'long' => 1.4,
          _ => 1.0,
        };

/// Pre-amp applied on top of ReplayGain during playback, in whole dB.
/// -7 dB targets -25 LUFS from the -18 LUFS tag reference.
double playbackNormalizationPreampFromJson(Object? value) =>
    value is num && value.isFinite
    ? value.toDouble().roundToDouble().clamp(-15, 6)
    : 0;

String playbackNormalizationModeFromJson(Object? value) =>
    value == 'album' ? 'album' : 'track';

/// Volume levels, in percent, above which the volume bar can ask first.
const loudVolumeLevels = [60, 70, 80, 90];

int loudVolumeLevelFromJson(Object? value) =>
    value is int && loudVolumeLevels.contains(value) ? value : 80;

/// When connecting headphones resumes playback: never, only a recent pause
/// caused by headphones or Bluetooth going away, or on every connection
/// (which also pauses on disconnect).
const headphoneResumeModes = ['off', 'after_disconnect', 'always'];

/// Older builds stored two switches. The broad one wins, then the narrow
/// one; an unknown value reads as off.
Object? readHeadphoneResume(Map<dynamic, dynamic> json, String key) {
  final value = json[key];
  if (headphoneResumeModes.contains(value)) return value;
  if (json['playOnHeadphonesConnected'] == true) return 'always';
  if (json['resumeOnOutputReconnect'] == true) return 'after_disconnect';
  return 'off';
}

String headphoneResumeFromJson(Object? value) =>
    headphoneResumeModes.contains(value) ? value! as String : 'off';

double musicHapticsLevelFromJson(Object? value) =>
    value is num && value.isFinite ? value.toDouble().clamp(0, 1) : 0.5;

double autoplayRandomnessFromJson(Object? value) =>
    value is num && value.isFinite ? value.toDouble().clamp(0, 1) : 0;

/// Slowest and fastest playback speed, as a factor of the normal speed.
const double minPlaybackSpeed = 0.5;
const double maxPlaybackSpeed = 2;

double playbackSpeedFromJson(Object? value) => value is num && value.isFinite
    ? value.toDouble().clamp(minPlaybackSpeed, maxPlaybackSpeed)
    : 1;

/// Largest gain either way, in dB: what the equalizer's input takes.
const double maxPlaybackGain = 12;

/// The gain in whole decibels.
double playbackGainFromJson(Object? value) => value is num && value.isFinite
    ? value.toDouble().roundToDouble().clamp(-maxPlaybackGain, maxPlaybackGain)
    : 0;

/// Largest pitch shift either way, in semitones.
const double maxPlaybackPitch = 12;

/// The jumps the back and forward buttons of an episode or audiobook offer.
const List<int> skipIntervalChoices = [5, 10, 15, 30, 45, 60];

int _skipSeconds(Object? value, int fallback) =>
    value is num && skipIntervalChoices.contains(value.toInt())
    ? value.toInt()
    : fallback;

int skipBackSecondsFromJson(Object? value) => _skipSeconds(value, 15);

int skipForwardSecondsFromJson(Object? value) => _skipSeconds(value, 30);

/// The pitch shift in whole semitones, the steps a key changes by.
double playbackPitchFromJson(Object? value) => value is num && value.isFinite
    ? value.toDouble().roundToDouble().clamp(
        -maxPlaybackPitch,
        maxPlaybackPitch,
      )
    : 0;

/// Smallest and largest Interface size, as a factor of the normal size.
const double minInterfaceScale = 0.8;
const double maxInterfaceScale = 1.3;

double interfaceScaleFromJson(Object? value) => value is num && value.isFinite
    ? value.toDouble().clamp(minInterfaceScale, maxInterfaceScale)
    : 1;

/// Slowest and fastest Animation speed, as a factor of the designed speed.
const double minAnimationSpeed = 0.5;
const double maxAnimationSpeed = 2;

double animationSpeedFromJson(Object? value) => value is num && value.isFinite
    ? value.toDouble().clamp(minAnimationSpeed, maxAnimationSpeed)
    : 1;

/// Sort choices offered by the Library, in display order.
const librarySortModes = [
  'latest',
  'oldest',
  'modified-newest',
  'modified-oldest',
  'size-desc',
  'size-asc',
  'a-z',
  'z-a',
  'artist-asc',
  'artist-desc',
  'album-asc',
  'album-desc',
  'year-asc',
  'year-desc',
  'release-newest',
  'release-oldest',
  'genre-asc',
  'genre-desc',
];

/// Additional orders that only make sense for individual songs.
const librarySongColumnSortModes = [
  'duration-asc',
  'duration-desc',
  'quality-asc',
  'quality-desc',
  'favorite-asc',
  'favorite-desc',
];

String librarySortModeFromJson(Object? value) =>
    value is String &&
        (librarySortModes.contains(value) ||
            librarySongColumnSortModes.contains(value))
    ? value
    : 'latest';

String libraryAlbumSortModeFromJson(Object? value) =>
    const [
      'a-z',
      'latest',
      'size-desc',
      'size-asc',
      'year-asc',
      'year-desc',
    ].contains(value)
    ? value as String
    : 'a-z';

String libraryArtistSortFromJson(Object? value) =>
    const ['songs', 'latest'].contains(value) ? value as String : 'a-z';

String libraryArtistAlbumSortFromJson(Object? value) =>
    const ['year-asc', 'a-z'].contains(value) ? value as String : 'year-desc';

const lyricsTranslationSaveToSongFile = 'songFile';
const lyricsTranslationSaveToMlrc = 'mlrc';

String lyricsTranslationSaveToFromJson(Object? value) =>
    value == lyricsTranslationSaveToMlrc
    ? lyricsTranslationSaveToMlrc
    : lyricsTranslationSaveToSongFile;

/// Offline romanization starts as the AI romanization switch was, so a
/// user who turned that off is not shown romanization they did not want.
Object? readLyricsRomanize(Map<dynamic, dynamic> json, String key) =>
    json[key] ?? json['lyricsAiRomanize'];

@JsonSerializable(explicitToJson: true)
class AppSettings {
  static const String homeFeedProviderOff = '__off__';
  static const String libraryQualityLabelBitrate = 'bitrate';
  static const String libraryQualityLabelFileFormat = 'file_format';
  static const String libraryQualityLabelBitDepthOnly = 'bit_depth_only';
  static const String libraryQualityLabelBitDepth = 'bit_depth';
  static const String libraryQualityLabelBitDepthBitrate = 'bit_depth_bitrate';
  static const String libraryQualityLabelSimple = 'simple';
  static const String librarySongTapPlay = 'play';
  static const String librarySongTapDetails = 'details';

  final String defaultService;
  final String audioQuality;
  final String filenameFormat;
  final String downloadDirectory;
  final String networkDownloadFolder;
  final String networkDownloadLabel;
  final String downloadDirectoryBookmark;
  final String storageMode; // 'app' or 'saf'
  final String downloadTreeUri; // SAF persistable tree URI
  final bool autoFallback;
  final bool embedMetadata;
  final List<String> excludedDownloadTags;

  /// Maximum width or height of remotely fetched artwork before embedding.
  /// Zero preserves the provider's original image.
  final int embeddedCoverMaxDimension;
  final String
  artistTagMode; // 'joined', 'split_vorbis' (Vorbis formats), or 'primary'
  final MetadataSeparators metadataSeparators;
  final bool embedLyrics;
  final bool embedReplayGain;
  // Apply ReplayGain/R128 tags as volume normalization in the built-in player.
  final bool playbackNormalization;
  @JsonKey(fromJson: playbackNormalizationPreampFromJson)
  final double playbackNormalizationPreamp;
  @JsonKey(fromJson: playbackNormalizationModeFromJson)
  final String playbackNormalizationMode; // 'track' or 'album'
  // The quietest song in the Library sets the pre-amp, in place of the value
  // above, so that no song has to be turned up.
  final bool playbackNormalizationAutomatic;
  // Also turn up songs whose tags ask for more gain, not only turn down.
  final bool playbackNormalizationBoost;
  // Decibels added to everything that keeps no gain of its own, on top of
  // normalization.
  @JsonKey(fromJson: playbackGainFromJson)
  final double playbackGain;
  // Ask before the app's volume bar goes above [loudVolumeLevel] percent.
  final bool confirmLoudVolume;
  @JsonKey(fromJson: loudVolumeLevelFromJson)
  final int loudVolumeLevel; // One of [loudVolumeLevels].
  final bool pauseOnMute;
  final bool pauseOnSleep; // Computers only.
  // One of [headphoneResumeModes].
  @JsonKey(readValue: readHeadphoneResume, fromJson: headphoneResumeFromJson)
  final String headphoneResume;
  // Play from a car, headphones or the system with nothing queued shuffles
  // the Library; a spoken request does regardless.
  final bool shuffleLibraryWhenEmpty;
  // Android: clearing the app from recent apps stops playback, playing or
  // paused, instead of leaving it running behind the notification.
  final bool stopWhenClearedFromRecents;
  // Start the next song the moment one ends; AutoMix replaces it while on.
  final bool gaplessPlayback;
  final bool autoMix;
  @JsonKey(fromJson: autoMixDurationFromJson)
  final int autoMixDuration;
  @JsonKey(unknownEnumValue: AutoMixEffect.auto)
  final AutoMixEffect autoMixEffect;
  @JsonKey(fromJson: autoMixSpeedFromJson)
  final double autoMixSpeed;
  @JsonKey(fromJson: autoMixPitchFromJson)
  final double autoMixPitch;
  final bool autoMixEcho;
  final bool autoMixLowPass;

  /// How readily AutoMix mixes two songs on their beats.
  @JsonKey(unknownEnumValue: AutoMixMatching.standard)
  final AutoMixMatching autoMixMatching;

  /// The next track of the same album follows without a mix, gapless when
  /// [gaplessPlayback] is on.
  final bool autoMixAlbumsStraight;

  /// Playback speed for every song, from [minPlaybackSpeed] to
  /// [maxPlaybackSpeed]; 1 is normal.
  @JsonKey(fromJson: playbackSpeedFromJson)
  final double playbackSpeed;

  /// True keeps the pitch while the speed changes; false lets the pitch
  /// follow the speed, as a record played faster or slower.
  final bool playbackKeepPitch;

  /// Pitch shift in whole semitones on top of [playbackKeepPitch], from
  /// -[maxPlaybackPitch] to [maxPlaybackPitch]; 0 is the original key.
  @JsonKey(fromJson: playbackPitchFromJson)
  final double playbackPitch;

  /// Seconds the back button of an episode or audiobook jumps.
  @JsonKey(fromJson: skipBackSecondsFromJson)
  final int skipBackSeconds;

  /// Seconds the forward button of an episode or audiobook jumps.
  @JsonKey(fromJson: skipForwardSecondsFromJson)
  final int skipForwardSeconds;

  /// Resume an episode or audiobook a few seconds earlier after a break.
  final bool resumeRewind;

  /// Show the Radio destination: live radio, podcasts and audiobooks.
  final bool showRadioTab;

  /// Look for new episodes of followed shows when the app opens.
  final bool podcastAutoRefresh;

  /// Post a notification when a followed show has a new episode.
  final bool podcastNewEpisodeNotice;

  /// Download new episodes of followed shows as they appear.
  final bool podcastAutoDownload;

  final bool podcastRemovePlayedDownloads;

  /// Where finished episode downloads go: empty keeps them in the app's own
  /// folder, else a folder path or an Android storage tree URI.
  final String podcastFolder;

  final String podcastFolderLabel;

  final bool autoBackupEnabled;

  /// How often an automatic backup is due: `daily` or `weekly`.
  final String autoBackupFrequency;

  /// Where automatic backups go: a folder path or an Android storage tree.
  final String autoBackupFolder;

  final String autoBackupFolderLabel;

  /// The iOS security-scoped bookmark of [autoBackupFolder].
  final String autoBackupFolderBookmark;
  AutoMixOptions get autoMixOptions => AutoMixOptions(
    durationSeconds: autoMixDuration,
    effect: autoMixEffect,
    speed: autoMixSpeed,
    pitchSemitones: autoMixPitch,
    echo: autoMixEcho,
    lowPass: autoMixLowPass,
    matching: autoMixMatching,
  );
  final bool discordRichPresenceEnabled;
  final bool usbBitPerfect;
  final bool usbDirect;
  final bool usbDsdOverPcm;
  final bool usbAllowFixedVolume;

  /// The highest sample rate the direct USB driver sets on the DAC, in Hz;
  /// a song above it is converted. 0 leaves the choice to the DAC.
  final int usbMaxSampleRate;

  /// High-pass TPDF instead of plain TPDF when the direct USB driver
  /// converts a song for a 16-bit output.
  final bool usbDitherHighPass;
  final bool dapExclusive;

  /// Android beta, off by default: play the music player and AutoMix through
  /// the app's own media3 engine instead of the platform MediaPlayer, which
  /// turning it off restores. Songs for the USB and AAudio outputs
  /// ([usbBitPerfect]) stay on the platform player. Applies from the next
  /// song.
  final bool media3Engine;

  /// Android, through [media3Engine] only: jump over silent passages. Off
  /// while AutoMix is on, whose fades follow the clock. While on, media3
  /// decodes to 16-bit, which its silence detection needs.
  final bool skipSilence;

  /// Android, iOS and macOS: let the system spatialize songs (Android
  /// spatialization behavior auto, Apple mono, stereo and multichannel).
  /// Off asks the system never to spatialize them. The app renders nothing.
  final bool spatialAudio;

  /// Windows: play Dolby songs (E-AC-3, AC-4) through Windows' own media
  /// engine, which keeps Dolby Atmos, instead of libmpv. On by default;
  /// exclusive output keeps every song on libmpv. Applies from the next
  /// song.
  final bool windowsDolbyEngine;

  /// Windows: how loud the Dolby decoders play Dolby songs. 'match' plays
  /// them near -14 LUFS like most music (E-AC-3 in Portable -14 mode, AC-4
  /// at a -14 output level); 'homeTheater' keeps Dolby's -31 LUFS home
  /// theater reference with the full dynamic range. A change reloads the
  /// Dolby song that is playing.
  final String windowsDolbyLoudness;

  /// Add to queue puts songs right after the current one, in the order they
  /// are added, before the rest of the list. Off, they go behind the list.
  final bool queuePlaysFirst;

  /// Adding a song already coming up in the queue moves that entry instead
  /// of queueing a second copy. The current and played entries stay.
  final bool queueNoDuplicates;

  /// The queue UIs stop reordering and swiping songs away; adding songs
  /// from elsewhere still works. Toggled from the queue header too.
  final bool queueLocked;

  /// Desktop: take the output device for the music player alone, bypassing
  /// the system mixer (WASAPI exclusive on Windows, hog mode on macOS, an
  /// ALSA `hw:` device on Linux). AutoMix and previews stay off while it is
  /// on.
  final bool exclusiveOutput;

  /// Linux: the ALSA device [exclusiveOutput] opens, as an mpv device name
  /// (`alsa/hw:CARD=…,DEV=…`). Empty picks the first card.
  final String exclusiveOutputDevice;

  /// What was set by hand for the outputs; the defaults leave it to the app.
  @JsonKey(fromJson: OutputTuning.fromJson, toJson: outputTuningToJson)
  final OutputTuning outputTuning;
  final bool autoplay;
  final bool autoplayPersonalization;
  @JsonKey(fromJson: autoplayRandomnessFromJson)
  final double autoplayRandomness;

  /// Analyze how each Library song sounds, on this device, so Autoplay picks
  /// songs that sound like the session. Off until turned on: decoding songs
  /// is heavy on low-end phones.
  final bool songAnalysis;

  /// Android: analyze the Library only while charging. The song playing is
  /// analyzed either way.
  final bool songAnalysisOnlyWhileCharging;
  final bool musicHaptics;
  @JsonKey(fromJson: musicHapticsLevelFromJson)
  final double musicHapticsSensitivity;
  @JsonKey(fromJson: musicHapticsLevelFromJson)
  final double musicHapticsStrength;
  @JsonKey(fromJson: playerCoverStyleFromJson)
  final String playerCoverStyle; // 'default' (card), 'fullscreen' or ''
  @JsonKey(fromJson: playerCoverFadeFromJson)
  final String playerCoverFade; // 'short', 'medium' or 'long'
  /// A full screen cover keeps its sides, and so ends above the title.
  final bool playerCoverWhole;

  /// The cover's colours drift behind the player where no artwork fills the
  /// page.
  final bool playerMovingBackground;

  /// Cover size: the share of its room the player's card cover takes.
  @JsonKey(fromJson: playerCoverSizeFromJson)
  final double playerCoverSize;
  final bool landscapeLyricsArtwork;
  final bool autoHideLyricsControls;

  /// An explicit auto-hide choice also applies if accessibility changes later.
  /// The default keeps playback controls available to assistive navigation.
  final bool autoHideLyricsControlsWithAccessibility;
  // Material: idle lyrics shrink the player to a slim bar, not hide it.
  final bool compactPlayer;

  /// The mixer in the lyrics menu, where songs can be taken apart.
  final bool songMixer;

  /// Whether the downloaded model does it, where the system could too.
  final bool songMixerModel;

  /// A slider for each part of the music, once the model is here.
  final bool songMixerSplit;

  /// Sliders that run up and down in place of sideways.
  final bool songMixerUpright;
  final bool isFirstLaunch;
  final bool checkForUpdates;
  final String updateChannel;
  final bool hasSearchedBefore;

  /// Material: Search shows its results as a stack of covers instead of a
  /// plain list.
  final bool coverSearch;

  /// Whether Search has said that one stroke takes several songs.
  final bool searchStrokeHintSeen;
  final String folderOrganization;
  final String folderPathTemplate;
  final bool createPlaylistFolder;
  final bool useAlbumArtistForFolders;
  final bool usePrimaryArtistOnly; // Strip featured artists from folder name
  final bool filterContributingArtistsInAlbumArtist;
  final String historyViewMode;
  final String historyFilterMode;
  @JsonKey(fromJson: librarySortModeFromJson)
  final String historySortMode;
  @JsonKey(fromJson: libraryAlbumSortModeFromJson)
  final String libraryAlbumSortMode;

  /// How Mornye's Artists list and an artist's albums are ordered.
  @JsonKey(fromJson: libraryArtistSortFromJson)
  final String libraryArtistSort;
  @JsonKey(fromJson: libraryArtistAlbumSortFromJson)
  final String libraryArtistAlbumSort;

  @JsonKey(unknownEnumValue: LibraryArtistGrouping.album)
  final LibraryArtistGrouping libraryArtistGrouping;

  /// Library view opened when switching to the Library tab:
  /// 'last' (keep last used), 'all', 'albums', 'singles', or 'playlists'.
  final String defaultLibraryView;

  /// Library badge text: measured bitrate, file format, bit depth,
  /// bit depth/sample rate, or the combined bit depth/bitrate label.
  final String libraryQualityLabelMode;
  final bool showAlbumTrackFormat;
  @JsonKey(unknownEnumValue: AlbumTrackTime.compact)
  final AlbumTrackTime albumTrackTime;

  /// Phones and tablets: a horizontal swipe on a song row plays it next or
  /// adds it to the queue.
  final bool swipeToQueue;

  /// Library artists without a picture are looked up by name through the
  /// extensions as their rows show. A chosen picture shows either way. Off
  /// unless chosen: a namesake with the same name lends the wrong face.
  final bool libraryArtistPictures;

  /// What a tap on a Library song row with a play button does:
  /// [librarySongTapDetails], the default, opens its details and the button
  /// plays; [librarySongTapPlay] plays it and the button opens its details.
  final String librarySongTap;
  final bool askQualityBeforeDownload;
  final bool enableLogging;
  final bool useExtensionProviders;
  final List<String>? downloadFallbackExtensionIds;
  final String? searchProvider;
  final String defaultSearchTab;

  /// Search results on wide screens: 'list' keeps the phone rows, 'grid'
  /// shows cover grids and shelves.
  final String searchViewMode;
  final String? homeFeedProvider;

  /// The Material Home's shortcuts, in order, by `HomeShortcut` name. Read
  /// them through `HomeShortcut.resolve`, which fills in unknown names.
  final List<String> homeShortcuts;

  /// Whether Home offers the last song again ("Continue listening").
  final bool homeContinueListening;

  /// Whether Home recommends songs outside the Library, asked from an
  /// extension with a few Library songs as the example.
  final bool homeRecommendations;

  /// The order of Home's sections and the ones turned off. Read what shows
  /// through [homeShows].
  @JsonKey(fromJson: homeLayoutFromJson)
  final HomeLayout homeLayout;

  /// How notifications, widgets and Live Activities look, and which there
  /// are.
  @JsonKey(fromJson: outsideLookFromJson)
  final OutsideLook outsideLook;

  /// The player over the lock screen, and the same page on a computer left
  /// alone.
  @JsonKey(fromJson: lockPlayerFromJson)
  final LockPlayerLook lockPlayer;

  /// The order of the Mornye Library overview's rows and the ones unchecked.
  @JsonKey(fromJson: libraryLayoutFromJson)
  final LibraryLayout libraryLayout;

  /// The Material selection bar's buttons in the person's order, by
  /// `SelectionActionId` name; the first ones that apply sit in the bar.
  /// Empty keeps the buttons the bar ships with.
  final List<String> selectionBarOrder;
  final bool separateSingles;
  final String singleFilenameFormat;
  final String albumFolderStructure;
  @JsonKey(unknownEnumValue: StartupTab.home)
  final StartupTab startupTab;
  final bool showExtensionStore;

  /// Installs store updates for enabled extensions after each background
  /// store check, but only while no download is queued or running.
  final bool autoUpdateExtensions;

  /// Shared-element (Hero) flights, e.g. the mini player artwork expanding
  /// into the full player. Off skips the flights entirely.
  final bool heroAnimationsEnabled;

  /// Asks Android for processor speed while something moves. The phone's
  /// battery saver pauses it.
  final bool performanceMode;

  /// Forces the shell's backdrop blur on even when the startup runtime
  /// profile disabled it for this device tier. Off means "follow the
  /// device default".
  final bool forceBackdropBlur;

  /// Phones and tablets: the status bar stays hidden in every screen and
  /// shows for a moment on a swipe from the top.
  final bool hideStatusBar;

  /// Material: a light snowfall behind the tab pages from 15 to 31
  /// December.
  final bool seasonalDecoration;

  /// Mornye on a computer: Songs is a striped table across the window. Off
  /// brings back the earlier inset list with fewer columns.
  final bool desktopSongsTable;

  /// Mornye on a phone or tablet: Songs names each file's format after its
  /// artist.
  final bool mornyeSongFormat;

  /// Material on a computer: the player at the bottom stays open with its
  /// controls, instead of only under the pointer.
  final bool desktopPlayerExpanded;

  /// In a resizable borderless window, when the top edge reveals the
  /// window controls over the page instead of reserving a row for them.
  @JsonKey(unknownEnumValue: BorderlessTitleBarAutoHide.nowPlaying)
  final BorderlessTitleBarAutoHide borderlessTitleBarAutoHide;

  @JsonKey(unknownEnumValue: DesktopCloseBehavior.quit)
  final DesktopCloseBehavior desktopCloseBehavior;

  /// Interface size: scales the whole app, on top of the automatic tablet
  /// and TV scale. 1 is the normal size.
  @JsonKey(fromJson: interfaceScaleFromJson)
  final double interfaceScale;

  /// Animation speed: how fast the app's own motion plays. 1 is the
  /// designed speed, 2 twice as fast.
  @JsonKey(fromJson: animationSpeedFromJson)
  final double animationSpeed;

  /// Whether the device decides which animations play.
  @JsonKey(unknownEnumValue: AnimationChoice.automatic)
  final AnimationChoice animationChoice;

  /// The parts without animations while [animationChoice] is custom.
  @JsonKey(fromJson: motionAreasFromJson, toJson: motionAreasToJson)
  final Set<MotionArea> animationsOff;
  final String
  extensionVerificationBrowserMode; // 'external_first' or 'in_app_first'
  final String locale;
  final String lyricsMode;
  final bool keepScreenOnLyrics;

  /// Show the line being sung in place of the song title on the lock screen.
  final bool lockScreenLyrics;

  /// Which saved text to show, falling back to the original on each line.
  @JsonKey(unknownEnumValue: LockScreenLyricsPreference.original)
  final LockScreenLyricsPreference lockScreenLyricsPreference;

  /// The lock screen line takes the artist's place and the title stays.
  final bool lockScreenLyricsKeepTitle;

  /// The line also shows in the notification of an unlocked phone.
  final bool lockScreenLyricsInNotification;

  /// The line also shows in the player widget on the home screen.
  final bool lockScreenLyricsInWidget;
  final bool motionArtworkEnabled;

  /// Mornye: animated artwork fills the screen once the player's controls
  /// have hidden, by themselves after a quiet spell or on a tap.
  final bool fullScreenMotionArtwork;

  /// Whether the status bar hides with those controls.
  final bool hideStatusBarInFullScreenMotion;

  /// Copy a download's animated cover into its album folder as `cover.mp4`.
  final bool saveMotionArtworkFile;

  /// Save a download's cover into its album folder as `folder.jpg`, for
  /// players that do not read the cover inside a song.
  final bool saveFolderCover;

  /// The longest side of that cover in pixels; 0 keeps the original.
  final int folderCoverMaxDimension;

  /// Delete the album and artist folders a deleted song leaves empty, inside
  /// the download and Local Library folders.
  final bool removeEmptyFolders;
  final bool listeningStatisticsEnabled;
  final bool autoConvertDownloads;
  // Re-download a Hi-Res request at LOSSLESS when the file measures as fake.
  final bool redownloadFakeHiRes;
  final String autoConvertFormat; // 'mp3', 'aac'/'alac' (M4A), 'opus', 'flac'
  final String autoConvertBitrate; // '128k', '160k', '192k', '256k', or '320k'
  final int autoConvertMaxBitDepth; // 0 retains the source bit depth.
  final int autoConvertMaxSampleRate; // 0 retains the source sample rate.
  final bool autoConvertSmartDither;
  // Smart Dither uses high-pass TPDF instead of plain TPDF.
  final bool autoConvertSmartDitherHighPass;
  final bool
  useAllFilesAccess; // Android 13+ only: enable MANAGE_EXTERNAL_STORAGE
  final bool autoExportFailedDownloads;
  final String
  downloadNetworkMode; // 'any' = WiFi + Mobile, 'wifi_only' = WiFi only
  final bool
  networkCompatibilityMode; // Try HTTP + allow invalid TLS cert for API requests
  final bool
  allowLocalNetwork; // Allow requests to private/local network targets (local proxy / custom DNS)
  final String
  songLinkRegion; // SongLink userCountry region code used for platform lookup
  final bool nativeDownloadWorkerEnabled; // Android service-owned worker
  final int
  concurrentDownloads; // Max simultaneous downloads in the Dart queue (1-3)

  final bool localLibraryEnabled;
  final String localLibraryPath;
  final String
  localLibraryBookmark; // Base64-encoded iOS security-scoped bookmark
  final bool localLibraryShowDuplicates;
  final String
  localLibraryAutoScan; // Auto-scan mode: 'off', 'on_open', 'daily', 'weekly'

  /// Hide a Mornye Link device's songs from the Library while it is not
  /// connected: a phone's on the desktop, a computer's on a phone.
  final bool linkHideDisconnectedSongs;

  final bool hasCompletedTutorial;

  final List<String> lyricsProviders;

  /// Take the best-timed lyrics any enabled provider has (word-synced, then
  /// line-synced, then plain) instead of the first provider's lyrics.
  /// [lyricsProviders] order still decides between equals.
  final bool lyricsPreferBestTiming;
  final bool
  lyricsMultiPersonWordByWord; // Enable v1/v2 + [bg:] tags for Apple/QQ syllable lyrics
  final bool
  lyricsAppleElrcWordSync; // Preserve Apple Music inline word timestamps for eLRC-capable players

  /// AI lyrics translation. The API key lives in secure storage, never here.
  final String lyricsAiProvider;

  /// API root of a custom OpenAI-compatible server.
  final String lyricsAiBaseUrl;

  /// Empty uses the provider's default model.
  final String lyricsAiModel;

  /// BCP-47 target language; empty follows the app language.
  final String lyricsTranslationLanguage;

  /// BCP-47 language for songs already in the target; empty leaves them
  /// untranslated.
  final String lyricsTranslationSecondLanguage;

  /// Optional guidance added to the translation prompt.
  final String lyricsAiInstruction;

  /// Translate lyrics without a translation as they open.
  final bool lyricsAutoTranslate;

  /// Ask the translation for a romanization of the lines written outside
  /// the Latin alphabet that offline romanization cannot give, while
  /// [lyricsRomanize] is on.
  final bool lyricsAiRomanize;

  /// Romanize lyrics written outside the Latin alphabet on the device,
  /// where their script allows it.
  @JsonKey(readValue: readLyricsRomanize)
  final bool lyricsRomanize;

  /// Show a line's romanization as the line, with the original under it.
  final bool lyricsRomanizedMainLine;

  /// Align AI translations and readings to sung words instead of whole lines.
  final bool lyricsAiWordSync;

  /// Listen to songs as they play, to time the words of lyrics that only
  /// time their lines.
  final bool lyricsTimeWords;

  /// Where saved lyrics translations go: [lyricsTranslationSaveToSongFile],
  /// the song's own lyrics where they can carry them, or
  /// [lyricsTranslationSaveToMlrc], a `.mlrc` file next to the song.
  @JsonKey(fromJson: lyricsTranslationSaveToFromJson)
  final String lyricsTranslationSaveTo;

  /// Save each lyrics translation once the player shows it.
  final bool lyricsTranslationAutoSave;

  /// Translate the lyrics of each finished download and save them with the
  /// song, so they show offline. Off by default: every download is a
  /// request on the user's API key.
  final bool lyricsTranslateDownloads;

  final String
  lastSeenVersion; // Last app version the user has acknowledged (e.g. '3.7.0')

  final bool deduplicateDownloads;
  final bool allowQualityVariants;
  final bool saveDownloadHistory;

  final String playerMode;
  final bool playerShowPronunciation;
  final bool playerShowTranslation;

  /// Whether the phone Now Playing screen shows its volume slider.
  final bool playerShowVolume;

  /// Whether the Now Playing screen shows the synced line being sung under
  /// the track title. Off by default; Lyrics settings turns it on.
  final bool playerShowLyricSnippet;

  /// Whether that line shows the song's translation instead of the sung
  /// line. Off by default, so the line reads as sung.
  final bool playerLyricSnippetTranslation;

  const AppSettings({
    this.defaultService = '',
    this.audioQuality = 'LOSSLESS',
    this.filenameFormat = '{title} - {artist}',
    this.downloadDirectory = '',
    this.networkDownloadFolder = '',
    this.networkDownloadLabel = '',
    this.downloadDirectoryBookmark = '',
    this.storageMode = 'app',
    this.downloadTreeUri = '',
    this.autoFallback = true,
    this.embedMetadata = true,
    this.excludedDownloadTags = const [],
    this.embeddedCoverMaxDimension = 0,
    this.artistTagMode = artistTagModeJoined,
    this.metadataSeparators = const MetadataSeparators(),
    this.embedLyrics = true,
    this.embedReplayGain = false,
    this.playbackNormalization = false,
    this.playbackNormalizationPreamp = 0,
    this.playbackNormalizationMode = 'track',
    this.playbackNormalizationAutomatic = false,
    this.playbackNormalizationBoost = false,
    this.playbackGain = 0,
    this.confirmLoudVolume = true,
    this.loudVolumeLevel = 80,
    this.pauseOnMute = true,
    this.pauseOnSleep = false,
    this.headphoneResume = 'off',
    this.shuffleLibraryWhenEmpty = true,
    this.stopWhenClearedFromRecents = false,
    this.gaplessPlayback = true,
    this.autoMix = false,
    this.autoMixDuration = 0,
    this.autoMixEffect = AutoMixEffect.auto,
    this.autoMixSpeed = 1,
    this.autoMixPitch = 0,
    this.autoMixEcho = false,
    this.autoMixLowPass = false,
    this.autoMixMatching = AutoMixMatching.standard,
    this.autoMixAlbumsStraight = true,
    this.playbackSpeed = 1,
    this.playbackKeepPitch = true,
    this.playbackPitch = 0,
    this.skipBackSeconds = 15,
    this.skipForwardSeconds = 30,
    this.resumeRewind = true,
    this.showRadioTab = true,
    this.podcastAutoRefresh = true,
    this.podcastNewEpisodeNotice = false,
    this.podcastAutoDownload = false,
    this.podcastRemovePlayedDownloads = true,
    this.podcastFolder = '',
    this.podcastFolderLabel = '',
    this.autoBackupEnabled = false,
    this.autoBackupFrequency = 'daily',
    this.autoBackupFolder = '',
    this.autoBackupFolderLabel = '',
    this.autoBackupFolderBookmark = '',
    this.discordRichPresenceEnabled = false,
    this.usbBitPerfect = false,
    this.usbDirect = false,
    this.usbDsdOverPcm = false,
    this.usbAllowFixedVolume = false,
    this.usbMaxSampleRate = 0,
    this.usbDitherHighPass = false,
    this.dapExclusive = false,
    this.media3Engine = false,
    this.skipSilence = false,
    this.spatialAudio = true,
    this.windowsDolbyEngine = true,
    this.windowsDolbyLoudness = 'match',
    this.queuePlaysFirst = false,
    this.queueNoDuplicates = false,
    this.queueLocked = false,
    this.exclusiveOutput = false,
    this.exclusiveOutputDevice = '',
    this.outputTuning = const OutputTuning(),
    this.autoplay = false,
    this.autoplayPersonalization = true,
    this.autoplayRandomness = 0,
    this.songAnalysis = false,
    this.songAnalysisOnlyWhileCharging = true,
    this.musicHaptics = false,
    this.musicHapticsSensitivity = 0.5,
    this.musicHapticsStrength = 0.5,
    this.playerCoverStyle = '',
    this.playerCoverFade = 'medium',
    this.playerCoverWhole = false,
    this.playerMovingBackground = false,
    this.playerCoverSize = 1,
    this.landscapeLyricsArtwork = false,
    this.autoHideLyricsControls = true,
    this.autoHideLyricsControlsWithAccessibility = false,
    this.compactPlayer = false,
    this.songMixer = true,
    this.songMixerModel = true,
    this.songMixerSplit = true,
    this.songMixerUpright = false,
    this.isFirstLaunch = true,
    this.checkForUpdates = true,
    this.updateChannel = 'stable',
    this.hasSearchedBefore = false,
    this.coverSearch = false,
    this.searchStrokeHintSeen = false,
    this.folderOrganization = 'none',
    this.folderPathTemplate = '{artist}/{album}',
    this.createPlaylistFolder = false,
    this.useAlbumArtistForFolders = true,
    this.usePrimaryArtistOnly = false,
    this.filterContributingArtistsInAlbumArtist = false,
    this.historyViewMode = 'grid',
    this.historyFilterMode = 'all',
    this.historySortMode = 'latest',
    this.libraryAlbumSortMode = 'a-z',
    this.libraryArtistSort = 'a-z',
    this.libraryArtistAlbumSort = 'year-desc',
    this.libraryArtistGrouping = LibraryArtistGrouping.album,
    this.defaultLibraryView = 'last',
    this.libraryQualityLabelMode = AppSettings.libraryQualityLabelBitDepthOnly,
    this.showAlbumTrackFormat = false,
    this.albumTrackTime = AlbumTrackTime.compact,
    this.swipeToQueue = true,
    this.libraryArtistPictures = false,
    this.librarySongTap = AppSettings.librarySongTapDetails,
    this.askQualityBeforeDownload = true,
    this.enableLogging = false,
    this.useExtensionProviders = true,
    this.downloadFallbackExtensionIds,
    this.searchProvider,
    this.defaultSearchTab = 'all',
    this.searchViewMode = 'list',
    this.homeFeedProvider,
    this.homeShortcuts = const [
      'shuffle',
      'equalizer',
      'listeningStats',
      'networkStorage',
    ],
    this.homeContinueListening = true,
    this.homeRecommendations = true,
    this.homeLayout = const HomeLayout(),
    this.outsideLook = const OutsideLook(),
    this.lockPlayer = const LockPlayerLook(),
    this.libraryLayout = const LibraryLayout(),
    this.selectionBarOrder = const [],
    this.separateSingles = false,
    this.singleFilenameFormat = '{title} - {artist}',
    this.albumFolderStructure = 'artist_album',
    this.startupTab = StartupTab.home,
    this.showExtensionStore = true,
    this.autoUpdateExtensions = true,
    this.heroAnimationsEnabled = true,
    this.performanceMode = true,
    this.forceBackdropBlur = false,
    this.hideStatusBar = false,
    this.seasonalDecoration = true,
    this.desktopSongsTable = true,
    this.mornyeSongFormat = false,
    this.desktopPlayerExpanded = false,
    this.borderlessTitleBarAutoHide = BorderlessTitleBarAutoHide.nowPlaying,
    this.desktopCloseBehavior = DesktopCloseBehavior.quit,
    this.interfaceScale = 1,
    this.animationSpeed = 1,
    this.animationChoice = AnimationChoice.automatic,
    this.animationsOff = const {},
    this.extensionVerificationBrowserMode = 'in_app_first',
    this.locale = 'system',
    this.lyricsMode = 'embed',
    this.keepScreenOnLyrics = true,
    this.lockScreenLyrics = false,
    this.lockScreenLyricsPreference = LockScreenLyricsPreference.original,
    this.lockScreenLyricsKeepTitle = false,
    this.lockScreenLyricsInNotification = false,
    this.lockScreenLyricsInWidget = false,
    this.motionArtworkEnabled = true,
    this.fullScreenMotionArtwork = false,
    this.hideStatusBarInFullScreenMotion = false,
    this.saveMotionArtworkFile = false,
    this.saveFolderCover = false,
    this.folderCoverMaxDimension = 0,
    this.removeEmptyFolders = true,
    this.listeningStatisticsEnabled = true,
    this.autoConvertDownloads = false,
    this.redownloadFakeHiRes = false,
    this.autoConvertFormat = 'mp3',
    this.autoConvertBitrate = '320k',
    this.autoConvertMaxBitDepth = 16,
    this.autoConvertMaxSampleRate = 48000,
    this.autoConvertSmartDither = true,
    this.autoConvertSmartDitherHighPass = false,
    this.useAllFilesAccess = false,
    this.autoExportFailedDownloads = false,
    this.downloadNetworkMode = 'any',
    this.networkCompatibilityMode = false,
    this.allowLocalNetwork = false,
    this.songLinkRegion = 'US',
    this.nativeDownloadWorkerEnabled = false,
    this.concurrentDownloads = 1,
    this.localLibraryEnabled = false,
    this.localLibraryPath = '',
    this.localLibraryBookmark = '',
    this.localLibraryShowDuplicates = true,
    this.localLibraryAutoScan = 'off',
    this.linkHideDisconnectedSongs = true,
    this.hasCompletedTutorial = false,
    this.lyricsProviders = const [
      'apple_music',
      'lrcred',
      'mornye_lyrics',
      'lyricsplus',
      'lrclib',
    ],
    this.lyricsPreferBestTiming = true,
    this.lyricsMultiPersonWordByWord = true,
    this.lyricsAppleElrcWordSync = true,
    this.lyricsAiProvider = 'openai',
    this.lyricsAiBaseUrl = '',
    this.lyricsAiModel = '',
    this.lyricsTranslationLanguage = '',
    this.lyricsTranslationSecondLanguage = '',
    this.lyricsAiInstruction = '',
    this.lyricsAutoTranslate = false,
    this.lyricsAiRomanize = true,
    this.lyricsRomanize = true,
    this.lyricsRomanizedMainLine = false,
    this.lyricsAiWordSync = false,
    this.lyricsTimeWords = false,
    this.lyricsTranslationSaveTo = lyricsTranslationSaveToSongFile,
    this.lyricsTranslationAutoSave = false,
    this.lyricsTranslateDownloads = false,
    this.lastSeenVersion = '',
    this.deduplicateDownloads = true,
    this.allowQualityVariants = false,
    this.saveDownloadHistory = true,
    this.playerMode = 'internal',
    this.playerShowPronunciation = true,
    this.playerShowTranslation = true,
    this.playerShowVolume = true,
    this.playerShowLyricSnippet = false,
    this.playerLyricSnippetTranslation = false,
  });

  @JsonKey(includeFromJson: false, includeToJson: false)
  Map<String, dynamic> get lyricsFetchOptions => {
    'multi_person_word_by_word': lyricsMultiPersonWordByWord,
    'apple_elrc_word_sync': lyricsAppleElrcWordSync,
    'prefer_best_timing': lyricsPreferBestTiming,
  };

  /// Whether this app plays the music. With another app chosen, settings
  /// that only shape the built-in player are hidden.
  bool get usesBuiltInPlayer => playerMode == 'internal';

  /// Whether Radio is a destination: switched on, and this app plays.
  bool get showsRadioTab => showRadioTab && usesBuiltInPlayer;

  StartupTab get effectiveStartupTab =>
      startupTab == StartupTab.radio && !showsRadioTab
      ? StartupTab.home
      : startupTab;

  /// The cover art style the player shows: the one chosen, else the app
  /// style's own, full screen in Material and a card in Mornye.
  String playerCoverStyleFor({required bool mornye}) =>
      playerCoverStyle.isNotEmpty
      ? playerCoverStyle
      : mornye
      ? 'default'
      : 'fullscreen';

  bool shouldAutoHideLyricsControls({required bool accessibleNavigation}) =>
      autoHideLyricsControls &&
      (!accessibleNavigation || autoHideLyricsControlsWithAccessibility);

  AppSettings copyWith({
    String? defaultService,
    String? audioQuality,
    String? filenameFormat,
    String? downloadDirectory,
    String? networkDownloadFolder,
    String? networkDownloadLabel,
    String? downloadDirectoryBookmark,
    String? storageMode,
    String? downloadTreeUri,
    bool? autoFallback,
    bool? embedMetadata,
    List<String>? excludedDownloadTags,
    int? embeddedCoverMaxDimension,
    String? artistTagMode,
    MetadataSeparators? metadataSeparators,
    bool? embedLyrics,
    bool? embedReplayGain,
    bool? playbackNormalization,
    double? playbackNormalizationPreamp,
    String? playbackNormalizationMode,
    bool? playbackNormalizationAutomatic,
    bool? playbackNormalizationBoost,
    double? playbackGain,
    bool? confirmLoudVolume,
    int? loudVolumeLevel,
    bool? pauseOnMute,
    bool? pauseOnSleep,
    String? headphoneResume,
    bool? shuffleLibraryWhenEmpty,
    bool? stopWhenClearedFromRecents,
    bool? gaplessPlayback,
    bool? autoMix,
    int? autoMixDuration,
    AutoMixEffect? autoMixEffect,
    double? autoMixSpeed,
    double? autoMixPitch,
    bool? autoMixEcho,
    bool? autoMixLowPass,
    AutoMixMatching? autoMixMatching,
    bool? autoMixAlbumsStraight,
    double? playbackSpeed,
    bool? playbackKeepPitch,
    double? playbackPitch,
    int? skipBackSeconds,
    int? skipForwardSeconds,
    bool? resumeRewind,
    bool? showRadioTab,
    bool? podcastAutoRefresh,
    bool? podcastNewEpisodeNotice,
    bool? podcastAutoDownload,
    bool? podcastRemovePlayedDownloads,
    String? podcastFolder,
    String? podcastFolderLabel,
    bool? autoBackupEnabled,
    String? autoBackupFrequency,
    String? autoBackupFolder,
    String? autoBackupFolderLabel,
    String? autoBackupFolderBookmark,
    bool? discordRichPresenceEnabled,
    bool? usbBitPerfect,
    bool? usbDirect,
    bool? usbDsdOverPcm,
    bool? usbAllowFixedVolume,
    int? usbMaxSampleRate,
    bool? usbDitherHighPass,
    bool? dapExclusive,
    bool? media3Engine,
    bool? skipSilence,
    bool? spatialAudio,
    bool? windowsDolbyEngine,
    String? windowsDolbyLoudness,
    bool? queuePlaysFirst,
    bool? queueNoDuplicates,
    bool? queueLocked,
    bool? exclusiveOutput,
    String? exclusiveOutputDevice,
    OutputTuning? outputTuning,
    bool? autoplay,
    bool? autoplayPersonalization,
    double? autoplayRandomness,
    bool? songAnalysis,
    bool? songAnalysisOnlyWhileCharging,
    bool? musicHaptics,
    double? musicHapticsSensitivity,
    double? musicHapticsStrength,
    String? playerCoverStyle,
    String? playerCoverFade,
    bool? playerCoverWhole,
    bool? playerMovingBackground,
    double? playerCoverSize,
    bool? landscapeLyricsArtwork,
    bool? autoHideLyricsControls,
    bool? autoHideLyricsControlsWithAccessibility,
    bool? compactPlayer,
    bool? songMixer,
    bool? songMixerModel,
    bool? songMixerSplit,
    bool? songMixerUpright,
    bool? isFirstLaunch,
    bool? checkForUpdates,
    String? updateChannel,
    bool? hasSearchedBefore,
    bool? coverSearch,
    bool? searchStrokeHintSeen,
    String? folderOrganization,
    String? folderPathTemplate,
    bool? createPlaylistFolder,
    bool? useAlbumArtistForFolders,
    bool? usePrimaryArtistOnly,
    bool? filterContributingArtistsInAlbumArtist,
    String? historyViewMode,
    String? historyFilterMode,
    String? historySortMode,
    String? libraryAlbumSortMode,
    String? libraryArtistSort,
    String? libraryArtistAlbumSort,
    LibraryArtistGrouping? libraryArtistGrouping,
    String? defaultLibraryView,
    String? libraryQualityLabelMode,
    bool? showAlbumTrackFormat,
    AlbumTrackTime? albumTrackTime,
    bool? swipeToQueue,
    bool? libraryArtistPictures,
    String? librarySongTap,
    bool? askQualityBeforeDownload,
    bool? enableLogging,
    bool? useExtensionProviders,
    List<String>? downloadFallbackExtensionIds,
    bool clearDownloadFallbackExtensionIds = false,
    String? searchProvider,
    bool clearSearchProvider = false,
    String? defaultSearchTab,
    String? searchViewMode,
    String? homeFeedProvider,
    bool clearHomeFeedProvider = false,
    List<String>? homeShortcuts,
    bool? homeContinueListening,
    bool? homeRecommendations,
    HomeLayout? homeLayout,
    OutsideLook? outsideLook,
    LockPlayerLook? lockPlayer,
    LibraryLayout? libraryLayout,
    List<String>? selectionBarOrder,
    bool? separateSingles,
    String? singleFilenameFormat,
    String? albumFolderStructure,
    StartupTab? startupTab,
    bool? showExtensionStore,
    bool? autoUpdateExtensions,
    bool? heroAnimationsEnabled,
    bool? performanceMode,
    bool? forceBackdropBlur,
    bool? hideStatusBar,
    bool? seasonalDecoration,
    bool? desktopSongsTable,
    bool? mornyeSongFormat,
    bool? desktopPlayerExpanded,
    BorderlessTitleBarAutoHide? borderlessTitleBarAutoHide,
    DesktopCloseBehavior? desktopCloseBehavior,
    double? interfaceScale,
    double? animationSpeed,
    AnimationChoice? animationChoice,
    Set<MotionArea>? animationsOff,
    String? extensionVerificationBrowserMode,
    String? locale,
    String? lyricsMode,
    bool? keepScreenOnLyrics,
    bool? lockScreenLyrics,
    LockScreenLyricsPreference? lockScreenLyricsPreference,
    bool? lockScreenLyricsKeepTitle,
    bool? lockScreenLyricsInNotification,
    bool? lockScreenLyricsInWidget,
    bool? motionArtworkEnabled,
    bool? fullScreenMotionArtwork,
    bool? hideStatusBarInFullScreenMotion,
    bool? saveMotionArtworkFile,
    bool? saveFolderCover,
    int? folderCoverMaxDimension,
    bool? removeEmptyFolders,
    bool? listeningStatisticsEnabled,
    bool? autoConvertDownloads,
    bool? redownloadFakeHiRes,
    String? autoConvertFormat,
    String? autoConvertBitrate,
    int? autoConvertMaxBitDepth,
    int? autoConvertMaxSampleRate,
    bool? autoConvertSmartDither,
    bool? autoConvertSmartDitherHighPass,
    bool? useAllFilesAccess,
    bool? autoExportFailedDownloads,
    String? downloadNetworkMode,
    bool? networkCompatibilityMode,
    bool? allowLocalNetwork,
    String? songLinkRegion,
    bool? nativeDownloadWorkerEnabled,
    int? concurrentDownloads,
    bool? localLibraryEnabled,
    String? localLibraryPath,
    String? localLibraryBookmark,
    bool? localLibraryShowDuplicates,
    String? localLibraryAutoScan,
    bool? linkHideDisconnectedSongs,
    bool? hasCompletedTutorial,
    List<String>? lyricsProviders,
    bool? lyricsPreferBestTiming,
    bool? lyricsMultiPersonWordByWord,
    bool? lyricsAppleElrcWordSync,
    String? lyricsAiProvider,
    String? lyricsAiBaseUrl,
    String? lyricsAiModel,
    String? lyricsTranslationLanguage,
    String? lyricsTranslationSecondLanguage,
    String? lyricsAiInstruction,
    bool? lyricsAutoTranslate,
    bool? lyricsAiRomanize,
    bool? lyricsRomanize,
    bool? lyricsRomanizedMainLine,
    bool? lyricsAiWordSync,
    bool? lyricsTimeWords,
    String? lyricsTranslationSaveTo,
    bool? lyricsTranslationAutoSave,
    bool? lyricsTranslateDownloads,
    String? lastSeenVersion,
    bool? deduplicateDownloads,
    bool? allowQualityVariants,
    bool? saveDownloadHistory,
    String? playerMode,
    bool? playerShowPronunciation,
    bool? playerShowTranslation,
    bool? playerShowVolume,
    bool? playerShowLyricSnippet,
    bool? playerLyricSnippetTranslation,
  }) {
    return AppSettings(
      defaultService: defaultService ?? this.defaultService,
      audioQuality: audioQuality ?? this.audioQuality,
      filenameFormat: filenameFormat ?? this.filenameFormat,
      downloadDirectory: downloadDirectory ?? this.downloadDirectory,
      networkDownloadFolder:
          networkDownloadFolder ?? this.networkDownloadFolder,
      networkDownloadLabel: networkDownloadLabel ?? this.networkDownloadLabel,
      downloadDirectoryBookmark:
          downloadDirectoryBookmark ?? this.downloadDirectoryBookmark,
      storageMode: storageMode ?? this.storageMode,
      downloadTreeUri: downloadTreeUri ?? this.downloadTreeUri,
      autoFallback: autoFallback ?? this.autoFallback,
      embedMetadata: embedMetadata ?? this.embedMetadata,
      excludedDownloadTags: excludedDownloadTags ?? this.excludedDownloadTags,
      embeddedCoverMaxDimension:
          embeddedCoverMaxDimension ?? this.embeddedCoverMaxDimension,
      artistTagMode: artistTagMode ?? this.artistTagMode,
      metadataSeparators: metadataSeparators ?? this.metadataSeparators,
      embedLyrics: embedLyrics ?? this.embedLyrics,
      embedReplayGain: embedReplayGain ?? this.embedReplayGain,
      playbackNormalization:
          playbackNormalization ?? this.playbackNormalization,
      playbackNormalizationPreamp:
          playbackNormalizationPreamp ?? this.playbackNormalizationPreamp,
      playbackNormalizationMode:
          playbackNormalizationMode ?? this.playbackNormalizationMode,
      playbackNormalizationAutomatic:
          playbackNormalizationAutomatic ?? this.playbackNormalizationAutomatic,
      playbackNormalizationBoost:
          playbackNormalizationBoost ?? this.playbackNormalizationBoost,
      playbackGain: playbackGain ?? this.playbackGain,
      confirmLoudVolume: confirmLoudVolume ?? this.confirmLoudVolume,
      loudVolumeLevel: loudVolumeLevel ?? this.loudVolumeLevel,
      pauseOnMute: pauseOnMute ?? this.pauseOnMute,
      pauseOnSleep: pauseOnSleep ?? this.pauseOnSleep,
      headphoneResume: headphoneResume ?? this.headphoneResume,
      shuffleLibraryWhenEmpty:
          shuffleLibraryWhenEmpty ?? this.shuffleLibraryWhenEmpty,
      stopWhenClearedFromRecents:
          stopWhenClearedFromRecents ?? this.stopWhenClearedFromRecents,
      gaplessPlayback: gaplessPlayback ?? this.gaplessPlayback,
      autoMix: autoMix ?? this.autoMix,
      autoMixDuration: autoMixDuration ?? this.autoMixDuration,
      autoMixEffect: autoMixEffect ?? this.autoMixEffect,
      autoMixSpeed: autoMixSpeed ?? this.autoMixSpeed,
      autoMixPitch: autoMixPitch ?? this.autoMixPitch,
      autoMixEcho: autoMixEcho ?? this.autoMixEcho,
      autoMixLowPass: autoMixLowPass ?? this.autoMixLowPass,
      autoMixMatching: autoMixMatching ?? this.autoMixMatching,
      autoMixAlbumsStraight:
          autoMixAlbumsStraight ?? this.autoMixAlbumsStraight,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      playbackKeepPitch: playbackKeepPitch ?? this.playbackKeepPitch,
      playbackPitch: playbackPitch ?? this.playbackPitch,
      skipBackSeconds: skipBackSeconds ?? this.skipBackSeconds,
      skipForwardSeconds: skipForwardSeconds ?? this.skipForwardSeconds,
      resumeRewind: resumeRewind ?? this.resumeRewind,
      showRadioTab: showRadioTab ?? this.showRadioTab,
      podcastAutoRefresh: podcastAutoRefresh ?? this.podcastAutoRefresh,
      podcastNewEpisodeNotice:
          podcastNewEpisodeNotice ?? this.podcastNewEpisodeNotice,
      podcastAutoDownload: podcastAutoDownload ?? this.podcastAutoDownload,
      podcastRemovePlayedDownloads:
          podcastRemovePlayedDownloads ?? this.podcastRemovePlayedDownloads,
      podcastFolder: podcastFolder ?? this.podcastFolder,
      podcastFolderLabel: podcastFolderLabel ?? this.podcastFolderLabel,
      autoBackupEnabled: autoBackupEnabled ?? this.autoBackupEnabled,
      autoBackupFrequency: autoBackupFrequency ?? this.autoBackupFrequency,
      autoBackupFolder: autoBackupFolder ?? this.autoBackupFolder,
      autoBackupFolderLabel:
          autoBackupFolderLabel ?? this.autoBackupFolderLabel,
      autoBackupFolderBookmark:
          autoBackupFolderBookmark ?? this.autoBackupFolderBookmark,
      discordRichPresenceEnabled:
          discordRichPresenceEnabled ?? this.discordRichPresenceEnabled,
      usbBitPerfect: usbBitPerfect ?? this.usbBitPerfect,
      usbDirect: usbDirect ?? this.usbDirect,
      usbDsdOverPcm: usbDsdOverPcm ?? this.usbDsdOverPcm,
      usbAllowFixedVolume: usbAllowFixedVolume ?? this.usbAllowFixedVolume,
      usbMaxSampleRate: usbMaxSampleRate ?? this.usbMaxSampleRate,
      usbDitherHighPass: usbDitherHighPass ?? this.usbDitherHighPass,
      dapExclusive: dapExclusive ?? this.dapExclusive,
      media3Engine: media3Engine ?? this.media3Engine,
      skipSilence: skipSilence ?? this.skipSilence,
      spatialAudio: spatialAudio ?? this.spatialAudio,
      windowsDolbyEngine: windowsDolbyEngine ?? this.windowsDolbyEngine,
      windowsDolbyLoudness: windowsDolbyLoudness ?? this.windowsDolbyLoudness,
      queuePlaysFirst: queuePlaysFirst ?? this.queuePlaysFirst,
      queueNoDuplicates: queueNoDuplicates ?? this.queueNoDuplicates,
      queueLocked: queueLocked ?? this.queueLocked,
      exclusiveOutput: exclusiveOutput ?? this.exclusiveOutput,
      exclusiveOutputDevice:
          exclusiveOutputDevice ?? this.exclusiveOutputDevice,
      outputTuning: outputTuning ?? this.outputTuning,
      autoplay: autoplay ?? this.autoplay,
      autoplayPersonalization:
          autoplayPersonalization ?? this.autoplayPersonalization,
      autoplayRandomness: autoplayRandomness ?? this.autoplayRandomness,
      songAnalysis: songAnalysis ?? this.songAnalysis,
      songAnalysisOnlyWhileCharging:
          songAnalysisOnlyWhileCharging ?? this.songAnalysisOnlyWhileCharging,
      musicHaptics: musicHaptics ?? this.musicHaptics,
      musicHapticsSensitivity:
          musicHapticsSensitivity ?? this.musicHapticsSensitivity,
      musicHapticsStrength: musicHapticsStrength ?? this.musicHapticsStrength,
      playerCoverStyle: playerCoverStyle ?? this.playerCoverStyle,
      playerCoverFade: playerCoverFade ?? this.playerCoverFade,
      playerCoverWhole: playerCoverWhole ?? this.playerCoverWhole,
      playerMovingBackground:
          playerMovingBackground ?? this.playerMovingBackground,
      playerCoverSize: playerCoverSize ?? this.playerCoverSize,
      landscapeLyricsArtwork:
          landscapeLyricsArtwork ?? this.landscapeLyricsArtwork,
      autoHideLyricsControls:
          autoHideLyricsControls ?? this.autoHideLyricsControls,
      autoHideLyricsControlsWithAccessibility:
          autoHideLyricsControlsWithAccessibility ??
          this.autoHideLyricsControlsWithAccessibility,
      compactPlayer: compactPlayer ?? this.compactPlayer,
      songMixer: songMixer ?? this.songMixer,
      songMixerModel: songMixerModel ?? this.songMixerModel,
      songMixerSplit: songMixerSplit ?? this.songMixerSplit,
      songMixerUpright: songMixerUpright ?? this.songMixerUpright,
      isFirstLaunch: isFirstLaunch ?? this.isFirstLaunch,
      checkForUpdates: checkForUpdates ?? this.checkForUpdates,
      updateChannel: updateChannel ?? this.updateChannel,
      hasSearchedBefore: hasSearchedBefore ?? this.hasSearchedBefore,
      coverSearch: coverSearch ?? this.coverSearch,
      searchStrokeHintSeen: searchStrokeHintSeen ?? this.searchStrokeHintSeen,
      folderOrganization: folderOrganization ?? this.folderOrganization,
      folderPathTemplate: folderPathTemplate ?? this.folderPathTemplate,
      createPlaylistFolder: createPlaylistFolder ?? this.createPlaylistFolder,
      useAlbumArtistForFolders:
          useAlbumArtistForFolders ?? this.useAlbumArtistForFolders,
      usePrimaryArtistOnly: usePrimaryArtistOnly ?? this.usePrimaryArtistOnly,
      filterContributingArtistsInAlbumArtist:
          filterContributingArtistsInAlbumArtist ??
          this.filterContributingArtistsInAlbumArtist,
      historyViewMode: historyViewMode ?? this.historyViewMode,
      historyFilterMode: historyFilterMode ?? this.historyFilterMode,
      historySortMode: historySortMode ?? this.historySortMode,
      libraryAlbumSortMode: libraryAlbumSortMode ?? this.libraryAlbumSortMode,
      libraryArtistSort: libraryArtistSort ?? this.libraryArtistSort,
      libraryArtistAlbumSort:
          libraryArtistAlbumSort ?? this.libraryArtistAlbumSort,
      libraryArtistGrouping:
          libraryArtistGrouping ?? this.libraryArtistGrouping,
      defaultLibraryView: defaultLibraryView ?? this.defaultLibraryView,
      libraryQualityLabelMode:
          libraryQualityLabelMode ?? this.libraryQualityLabelMode,
      showAlbumTrackFormat: showAlbumTrackFormat ?? this.showAlbumTrackFormat,
      albumTrackTime: albumTrackTime ?? this.albumTrackTime,
      swipeToQueue: swipeToQueue ?? this.swipeToQueue,
      libraryArtistPictures:
          libraryArtistPictures ?? this.libraryArtistPictures,
      librarySongTap: librarySongTap ?? this.librarySongTap,
      askQualityBeforeDownload:
          askQualityBeforeDownload ?? this.askQualityBeforeDownload,
      enableLogging: enableLogging ?? this.enableLogging,
      useExtensionProviders:
          useExtensionProviders ?? this.useExtensionProviders,
      downloadFallbackExtensionIds: clearDownloadFallbackExtensionIds
          ? null
          : (downloadFallbackExtensionIds ?? this.downloadFallbackExtensionIds),
      searchProvider: clearSearchProvider
          ? null
          : (searchProvider ?? this.searchProvider),
      defaultSearchTab: defaultSearchTab ?? this.defaultSearchTab,
      searchViewMode: searchViewMode ?? this.searchViewMode,
      homeFeedProvider: clearHomeFeedProvider
          ? null
          : (homeFeedProvider ?? this.homeFeedProvider),
      homeShortcuts: homeShortcuts ?? this.homeShortcuts,
      homeContinueListening:
          homeContinueListening ?? this.homeContinueListening,
      homeRecommendations: homeRecommendations ?? this.homeRecommendations,
      homeLayout: homeLayout ?? this.homeLayout,
      outsideLook: outsideLook ?? this.outsideLook,
      lockPlayer: lockPlayer ?? this.lockPlayer,
      libraryLayout: libraryLayout ?? this.libraryLayout,
      selectionBarOrder: selectionBarOrder ?? this.selectionBarOrder,
      separateSingles: separateSingles ?? this.separateSingles,
      singleFilenameFormat: singleFilenameFormat ?? this.singleFilenameFormat,
      albumFolderStructure: albumFolderStructure ?? this.albumFolderStructure,
      startupTab: startupTab ?? this.startupTab,
      showExtensionStore: showExtensionStore ?? this.showExtensionStore,
      autoUpdateExtensions: autoUpdateExtensions ?? this.autoUpdateExtensions,
      heroAnimationsEnabled:
          heroAnimationsEnabled ?? this.heroAnimationsEnabled,
      performanceMode: performanceMode ?? this.performanceMode,
      forceBackdropBlur: forceBackdropBlur ?? this.forceBackdropBlur,
      hideStatusBar: hideStatusBar ?? this.hideStatusBar,
      seasonalDecoration: seasonalDecoration ?? this.seasonalDecoration,
      desktopSongsTable: desktopSongsTable ?? this.desktopSongsTable,
      mornyeSongFormat: mornyeSongFormat ?? this.mornyeSongFormat,
      desktopPlayerExpanded:
          desktopPlayerExpanded ?? this.desktopPlayerExpanded,
      borderlessTitleBarAutoHide:
          borderlessTitleBarAutoHide ?? this.borderlessTitleBarAutoHide,
      desktopCloseBehavior: desktopCloseBehavior ?? this.desktopCloseBehavior,
      interfaceScale: interfaceScale ?? this.interfaceScale,
      animationSpeed: animationSpeed ?? this.animationSpeed,
      animationChoice: animationChoice ?? this.animationChoice,
      animationsOff: animationsOff ?? this.animationsOff,
      extensionVerificationBrowserMode:
          extensionVerificationBrowserMode ??
          this.extensionVerificationBrowserMode,
      locale: locale ?? this.locale,
      lyricsMode: lyricsMode ?? this.lyricsMode,
      keepScreenOnLyrics: keepScreenOnLyrics ?? this.keepScreenOnLyrics,
      lockScreenLyrics: lockScreenLyrics ?? this.lockScreenLyrics,
      lockScreenLyricsPreference:
          lockScreenLyricsPreference ?? this.lockScreenLyricsPreference,
      lockScreenLyricsKeepTitle:
          lockScreenLyricsKeepTitle ?? this.lockScreenLyricsKeepTitle,
      lockScreenLyricsInNotification:
          lockScreenLyricsInNotification ?? this.lockScreenLyricsInNotification,
      lockScreenLyricsInWidget:
          lockScreenLyricsInWidget ?? this.lockScreenLyricsInWidget,
      motionArtworkEnabled: motionArtworkEnabled ?? this.motionArtworkEnabled,
      fullScreenMotionArtwork:
          fullScreenMotionArtwork ?? this.fullScreenMotionArtwork,
      hideStatusBarInFullScreenMotion:
          hideStatusBarInFullScreenMotion ??
          this.hideStatusBarInFullScreenMotion,
      saveMotionArtworkFile:
          saveMotionArtworkFile ?? this.saveMotionArtworkFile,
      saveFolderCover: saveFolderCover ?? this.saveFolderCover,
      folderCoverMaxDimension:
          folderCoverMaxDimension ?? this.folderCoverMaxDimension,
      removeEmptyFolders: removeEmptyFolders ?? this.removeEmptyFolders,
      listeningStatisticsEnabled:
          listeningStatisticsEnabled ?? this.listeningStatisticsEnabled,
      autoConvertDownloads: autoConvertDownloads ?? this.autoConvertDownloads,
      redownloadFakeHiRes: redownloadFakeHiRes ?? this.redownloadFakeHiRes,
      autoConvertFormat: autoConvertFormat ?? this.autoConvertFormat,
      autoConvertBitrate: autoConvertBitrate ?? this.autoConvertBitrate,
      autoConvertMaxBitDepth:
          autoConvertMaxBitDepth ?? this.autoConvertMaxBitDepth,
      autoConvertMaxSampleRate:
          autoConvertMaxSampleRate ?? this.autoConvertMaxSampleRate,
      autoConvertSmartDither:
          autoConvertSmartDither ?? this.autoConvertSmartDither,
      autoConvertSmartDitherHighPass:
          autoConvertSmartDitherHighPass ?? this.autoConvertSmartDitherHighPass,
      useAllFilesAccess: useAllFilesAccess ?? this.useAllFilesAccess,
      autoExportFailedDownloads:
          autoExportFailedDownloads ?? this.autoExportFailedDownloads,
      downloadNetworkMode: downloadNetworkMode ?? this.downloadNetworkMode,
      networkCompatibilityMode:
          networkCompatibilityMode ?? this.networkCompatibilityMode,
      allowLocalNetwork: allowLocalNetwork ?? this.allowLocalNetwork,
      songLinkRegion: songLinkRegion ?? this.songLinkRegion,
      nativeDownloadWorkerEnabled:
          nativeDownloadWorkerEnabled ?? this.nativeDownloadWorkerEnabled,
      concurrentDownloads: concurrentDownloads ?? this.concurrentDownloads,
      localLibraryEnabled: localLibraryEnabled ?? this.localLibraryEnabled,
      localLibraryPath: localLibraryPath ?? this.localLibraryPath,
      localLibraryBookmark: localLibraryBookmark ?? this.localLibraryBookmark,
      localLibraryShowDuplicates:
          localLibraryShowDuplicates ?? this.localLibraryShowDuplicates,
      localLibraryAutoScan: localLibraryAutoScan ?? this.localLibraryAutoScan,
      linkHideDisconnectedSongs:
          linkHideDisconnectedSongs ?? this.linkHideDisconnectedSongs,
      hasCompletedTutorial: hasCompletedTutorial ?? this.hasCompletedTutorial,
      lyricsProviders: lyricsProviders ?? this.lyricsProviders,
      lyricsPreferBestTiming:
          lyricsPreferBestTiming ?? this.lyricsPreferBestTiming,
      lyricsMultiPersonWordByWord:
          lyricsMultiPersonWordByWord ?? this.lyricsMultiPersonWordByWord,
      lyricsAppleElrcWordSync:
          lyricsAppleElrcWordSync ?? this.lyricsAppleElrcWordSync,
      lyricsAiProvider: lyricsAiProvider ?? this.lyricsAiProvider,
      lyricsAiBaseUrl: lyricsAiBaseUrl ?? this.lyricsAiBaseUrl,
      lyricsAiModel: lyricsAiModel ?? this.lyricsAiModel,
      lyricsTranslationLanguage:
          lyricsTranslationLanguage ?? this.lyricsTranslationLanguage,
      lyricsTranslationSecondLanguage:
          lyricsTranslationSecondLanguage ??
          this.lyricsTranslationSecondLanguage,
      lyricsAiInstruction: lyricsAiInstruction ?? this.lyricsAiInstruction,
      lyricsAutoTranslate: lyricsAutoTranslate ?? this.lyricsAutoTranslate,
      lyricsAiRomanize: lyricsAiRomanize ?? this.lyricsAiRomanize,
      lyricsRomanize: lyricsRomanize ?? this.lyricsRomanize,
      lyricsRomanizedMainLine:
          lyricsRomanizedMainLine ?? this.lyricsRomanizedMainLine,
      lyricsAiWordSync: lyricsAiWordSync ?? this.lyricsAiWordSync,
      lyricsTimeWords: lyricsTimeWords ?? this.lyricsTimeWords,
      lyricsTranslationSaveTo:
          lyricsTranslationSaveTo ?? this.lyricsTranslationSaveTo,
      lyricsTranslationAutoSave:
          lyricsTranslationAutoSave ?? this.lyricsTranslationAutoSave,
      lyricsTranslateDownloads:
          lyricsTranslateDownloads ?? this.lyricsTranslateDownloads,
      lastSeenVersion: lastSeenVersion ?? this.lastSeenVersion,
      deduplicateDownloads: deduplicateDownloads ?? this.deduplicateDownloads,
      allowQualityVariants: allowQualityVariants ?? this.allowQualityVariants,
      saveDownloadHistory: saveDownloadHistory ?? this.saveDownloadHistory,
      playerMode: playerMode ?? this.playerMode,
      playerShowPronunciation:
          playerShowPronunciation ?? this.playerShowPronunciation,
      playerShowTranslation:
          playerShowTranslation ?? this.playerShowTranslation,
      playerShowVolume: playerShowVolume ?? this.playerShowVolume,
      playerShowLyricSnippet:
          playerShowLyricSnippet ?? this.playerShowLyricSnippet,
      playerLyricSnippetTranslation:
          playerLyricSnippetTranslation ?? this.playerLyricSnippetTranslation,
    );
  }

  /// Whether Home shows [section]. Continue listening and Recommended for
  /// you keep the switches they had before the layout.
  bool homeShows(HomeSection section) => switch (section) {
    HomeSection.continueListening => homeContinueListening,
    HomeSection.recommended => homeRecommendations,
    _ => homeLayout.shows(section),
  };

  /// Lyrics sources that Paxsenix no longer offers; a saved order drops them.
  static const _retiredLyricsProviders = {
    'netease',
    'musixmatch',
    'spotify',
    'deezer',
    'youtube',
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final settings = _$AppSettingsFromJson(json);
    final saved = settings.lyricsProviders;
    final providers = {
      for (final provider in saved)
        if (!_retiredLyricsProviders.contains(provider))
          provider == 'spotiflac_lyrics' ? 'mornye_lyrics' : provider,
    }.toList();
    if (listEquals(saved, providers)) return settings;
    return settings.copyWith(
      lyricsProviders: providers.isEmpty
          ? const AppSettings().lyricsProviders
          : providers,
    );
  }
  Map<String, dynamic> toJson() => {
    ..._$AppSettingsToJson(this),
    // Builds before [headphoneResume] read this switch, so a downgrade or
    // a backup opened by one keeps Always.
    'playOnHeadphonesConnected': headphoneResume == 'always',
  };
}
