// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AppSettings _$AppSettingsFromJson(Map<String, dynamic> json) => AppSettings(
  defaultService: json['defaultService'] as String? ?? '',
  audioQuality: json['audioQuality'] as String? ?? 'LOSSLESS',
  filenameFormat: json['filenameFormat'] as String? ?? '{title} - {artist}',
  downloadDirectory: json['downloadDirectory'] as String? ?? '',
  networkDownloadFolder: json['networkDownloadFolder'] as String? ?? '',
  networkDownloadLabel: json['networkDownloadLabel'] as String? ?? '',
  downloadDirectoryBookmark: json['downloadDirectoryBookmark'] as String? ?? '',
  storageMode: json['storageMode'] as String? ?? 'app',
  downloadTreeUri: json['downloadTreeUri'] as String? ?? '',
  autoFallback: json['autoFallback'] as bool? ?? true,
  embedMetadata: json['embedMetadata'] as bool? ?? true,
  excludedDownloadTags:
      (json['excludedDownloadTags'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const [],
  embeddedCoverMaxDimension:
      (json['embeddedCoverMaxDimension'] as num?)?.toInt() ?? 0,
  artistTagMode: json['artistTagMode'] as String? ?? artistTagModeJoined,
  metadataSeparators: json['metadataSeparators'] == null
      ? const MetadataSeparators()
      : MetadataSeparators.fromJson(
          json['metadataSeparators'] as Map<String, dynamic>,
        ),
  embedLyrics: json['embedLyrics'] as bool? ?? true,
  embedReplayGain: json['embedReplayGain'] as bool? ?? false,
  playbackNormalization: json['playbackNormalization'] as bool? ?? false,
  playbackNormalizationPreamp: json['playbackNormalizationPreamp'] == null
      ? 0
      : playbackNormalizationPreampFromJson(
          json['playbackNormalizationPreamp'],
        ),
  playbackNormalizationMode: json['playbackNormalizationMode'] == null
      ? 'track'
      : playbackNormalizationModeFromJson(json['playbackNormalizationMode']),
  playbackNormalizationAutomatic:
      json['playbackNormalizationAutomatic'] as bool? ?? false,
  playbackNormalizationBoost:
      json['playbackNormalizationBoost'] as bool? ?? false,
  playbackGain: json['playbackGain'] == null
      ? 0
      : playbackGainFromJson(json['playbackGain']),
  confirmLoudVolume: json['confirmLoudVolume'] as bool? ?? true,
  loudVolumeLevel: json['loudVolumeLevel'] == null
      ? 80
      : loudVolumeLevelFromJson(json['loudVolumeLevel']),
  pauseOnMute: json['pauseOnMute'] as bool? ?? true,
  pauseOnSleep: json['pauseOnSleep'] as bool? ?? false,
  headphoneResume: readHeadphoneResume(json, 'headphoneResume') == null
      ? 'off'
      : headphoneResumeFromJson(readHeadphoneResume(json, 'headphoneResume')),
  shuffleLibraryWhenEmpty: json['shuffleLibraryWhenEmpty'] as bool? ?? true,
  stopWhenClearedFromRecents:
      json['stopWhenClearedFromRecents'] as bool? ?? false,
  gaplessPlayback: json['gaplessPlayback'] as bool? ?? true,
  autoMix: json['autoMix'] as bool? ?? false,
  autoMixDuration: json['autoMixDuration'] == null
      ? 0
      : autoMixDurationFromJson(json['autoMixDuration']),
  autoMixEffect:
      $enumDecodeNullable(
        _$AutoMixEffectEnumMap,
        json['autoMixEffect'],
        unknownValue: AutoMixEffect.auto,
      ) ??
      AutoMixEffect.auto,
  autoMixSpeed: json['autoMixSpeed'] == null
      ? 1
      : autoMixSpeedFromJson(json['autoMixSpeed']),
  autoMixPitch: json['autoMixPitch'] == null
      ? 0
      : autoMixPitchFromJson(json['autoMixPitch']),
  autoMixEcho: json['autoMixEcho'] as bool? ?? false,
  autoMixLowPass: json['autoMixLowPass'] as bool? ?? false,
  autoMixMatching:
      $enumDecodeNullable(
        _$AutoMixMatchingEnumMap,
        json['autoMixMatching'],
        unknownValue: AutoMixMatching.standard,
      ) ??
      AutoMixMatching.standard,
  autoMixAlbumsStraight: json['autoMixAlbumsStraight'] as bool? ?? true,
  playbackSpeed: json['playbackSpeed'] == null
      ? 1
      : playbackSpeedFromJson(json['playbackSpeed']),
  playbackKeepPitch: json['playbackKeepPitch'] as bool? ?? true,
  playbackPitch: json['playbackPitch'] == null
      ? 0
      : playbackPitchFromJson(json['playbackPitch']),
  skipBackSeconds: json['skipBackSeconds'] == null
      ? 15
      : skipBackSecondsFromJson(json['skipBackSeconds']),
  skipForwardSeconds: json['skipForwardSeconds'] == null
      ? 30
      : skipForwardSecondsFromJson(json['skipForwardSeconds']),
  resumeRewind: json['resumeRewind'] as bool? ?? true,
  showRadioTab: json['showRadioTab'] as bool? ?? true,
  podcastAutoRefresh: json['podcastAutoRefresh'] as bool? ?? true,
  podcastNewEpisodeNotice: json['podcastNewEpisodeNotice'] as bool? ?? false,
  podcastAutoDownload: json['podcastAutoDownload'] as bool? ?? false,
  podcastRemovePlayedDownloads:
      json['podcastRemovePlayedDownloads'] as bool? ?? true,
  podcastFolder: json['podcastFolder'] as String? ?? '',
  podcastFolderLabel: json['podcastFolderLabel'] as String? ?? '',
  autoBackupEnabled: json['autoBackupEnabled'] as bool? ?? false,
  autoBackupFrequency: json['autoBackupFrequency'] as String? ?? 'daily',
  autoBackupFolder: json['autoBackupFolder'] as String? ?? '',
  autoBackupFolderLabel: json['autoBackupFolderLabel'] as String? ?? '',
  autoBackupFolderBookmark: json['autoBackupFolderBookmark'] as String? ?? '',
  discordRichPresenceEnabled:
      json['discordRichPresenceEnabled'] as bool? ?? false,
  usbBitPerfect: json['usbBitPerfect'] as bool? ?? false,
  usbDirect: json['usbDirect'] as bool? ?? false,
  usbDsdOverPcm: json['usbDsdOverPcm'] as bool? ?? false,
  usbAllowFixedVolume: json['usbAllowFixedVolume'] as bool? ?? false,
  usbMaxSampleRate: (json['usbMaxSampleRate'] as num?)?.toInt() ?? 0,
  usbDitherHighPass: json['usbDitherHighPass'] as bool? ?? false,
  dapExclusive: json['dapExclusive'] as bool? ?? false,
  media3Engine: json['media3Engine'] as bool? ?? false,
  skipSilence: json['skipSilence'] as bool? ?? false,
  spatialAudio: json['spatialAudio'] as bool? ?? true,
  windowsDolbyEngine: json['windowsDolbyEngine'] as bool? ?? true,
  windowsDolbyLoudness: json['windowsDolbyLoudness'] as String? ?? 'match',
  queuePlaysFirst: json['queuePlaysFirst'] as bool? ?? false,
  queueNoDuplicates: json['queueNoDuplicates'] as bool? ?? false,
  queueLocked: json['queueLocked'] as bool? ?? false,
  exclusiveOutput: json['exclusiveOutput'] as bool? ?? false,
  exclusiveOutputDevice: json['exclusiveOutputDevice'] as String? ?? '',
  outputTuning: json['outputTuning'] == null
      ? const OutputTuning()
      : OutputTuning.fromJson(json['outputTuning']),
  autoplay: json['autoplay'] as bool? ?? false,
  autoplayPersonalization: json['autoplayPersonalization'] as bool? ?? true,
  autoplayRandomness: json['autoplayRandomness'] == null
      ? 0
      : autoplayRandomnessFromJson(json['autoplayRandomness']),
  songAnalysis: json['songAnalysis'] as bool? ?? false,
  songAnalysisOnlyWhileCharging:
      json['songAnalysisOnlyWhileCharging'] as bool? ?? true,
  musicHaptics: json['musicHaptics'] as bool? ?? false,
  musicHapticsSensitivity: json['musicHapticsSensitivity'] == null
      ? 0.5
      : musicHapticsLevelFromJson(json['musicHapticsSensitivity']),
  musicHapticsStrength: json['musicHapticsStrength'] == null
      ? 0.5
      : musicHapticsLevelFromJson(json['musicHapticsStrength']),
  playerCoverStyle: json['playerCoverStyle'] == null
      ? ''
      : playerCoverStyleFromJson(json['playerCoverStyle']),
  playerCoverFade: json['playerCoverFade'] == null
      ? 'medium'
      : playerCoverFadeFromJson(json['playerCoverFade']),
  playerCoverWhole: json['playerCoverWhole'] as bool? ?? false,
  playerMovingBackground: json['playerMovingBackground'] as bool? ?? false,
  playerCoverSize: json['playerCoverSize'] == null
      ? 1
      : playerCoverSizeFromJson(json['playerCoverSize']),
  landscapeLyricsArtwork: json['landscapeLyricsArtwork'] as bool? ?? false,
  autoHideLyricsControls: json['autoHideLyricsControls'] as bool? ?? true,
  autoHideLyricsControlsWithAccessibility:
      json['autoHideLyricsControlsWithAccessibility'] as bool? ?? false,
  compactPlayer: json['compactPlayer'] as bool? ?? false,
  songMixer: json['songMixer'] as bool? ?? true,
  songMixerModel: json['songMixerModel'] as bool? ?? true,
  songMixerSplit: json['songMixerSplit'] as bool? ?? true,
  songMixerUpright: json['songMixerUpright'] as bool? ?? false,
  isFirstLaunch: json['isFirstLaunch'] as bool? ?? true,
  checkForUpdates: json['checkForUpdates'] as bool? ?? true,
  updateChannel: json['updateChannel'] as String? ?? 'stable',
  hasSearchedBefore: json['hasSearchedBefore'] as bool? ?? false,
  coverSearch: json['coverSearch'] as bool? ?? false,
  searchStrokeHintSeen: json['searchStrokeHintSeen'] as bool? ?? false,
  folderOrganization: json['folderOrganization'] as String? ?? 'none',
  folderPathTemplate:
      json['folderPathTemplate'] as String? ?? '{artist}/{album}',
  createPlaylistFolder: json['createPlaylistFolder'] as bool? ?? false,
  useAlbumArtistForFolders: json['useAlbumArtistForFolders'] as bool? ?? true,
  usePrimaryArtistOnly: json['usePrimaryArtistOnly'] as bool? ?? false,
  filterContributingArtistsInAlbumArtist:
      json['filterContributingArtistsInAlbumArtist'] as bool? ?? false,
  historyViewMode: json['historyViewMode'] as String? ?? 'grid',
  historyFilterMode: json['historyFilterMode'] as String? ?? 'all',
  historySortMode: json['historySortMode'] == null
      ? 'latest'
      : librarySortModeFromJson(json['historySortMode']),
  libraryAlbumSortMode: json['libraryAlbumSortMode'] == null
      ? 'a-z'
      : libraryAlbumSortModeFromJson(json['libraryAlbumSortMode']),
  libraryArtistSort: json['libraryArtistSort'] == null
      ? 'a-z'
      : libraryArtistSortFromJson(json['libraryArtistSort']),
  libraryArtistAlbumSort: json['libraryArtistAlbumSort'] == null
      ? 'year-desc'
      : libraryArtistAlbumSortFromJson(json['libraryArtistAlbumSort']),
  libraryArtistGrouping:
      $enumDecodeNullable(
        _$LibraryArtistGroupingEnumMap,
        json['libraryArtistGrouping'],
        unknownValue: LibraryArtistGrouping.album,
      ) ??
      LibraryArtistGrouping.album,
  defaultLibraryView: json['defaultLibraryView'] as String? ?? 'last',
  libraryQualityLabelMode:
      json['libraryQualityLabelMode'] as String? ??
      AppSettings.libraryQualityLabelBitDepthOnly,
  showAlbumTrackFormat: json['showAlbumTrackFormat'] as bool? ?? false,
  albumTrackTime:
      $enumDecodeNullable(
        _$AlbumTrackTimeEnumMap,
        json['albumTrackTime'],
        unknownValue: AlbumTrackTime.compact,
      ) ??
      AlbumTrackTime.compact,
  swipeToQueue: json['swipeToQueue'] as bool? ?? true,
  libraryArtistPictures: json['libraryArtistPictures'] as bool? ?? false,
  librarySongTap:
      json['librarySongTap'] as String? ?? AppSettings.librarySongTapDetails,
  askQualityBeforeDownload: json['askQualityBeforeDownload'] as bool? ?? true,
  enableLogging: json['enableLogging'] as bool? ?? false,
  useExtensionProviders: json['useExtensionProviders'] as bool? ?? true,
  downloadFallbackExtensionIds:
      (json['downloadFallbackExtensionIds'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList(),
  searchProvider: json['searchProvider'] as String?,
  defaultSearchTab: json['defaultSearchTab'] as String? ?? 'all',
  searchViewMode: json['searchViewMode'] as String? ?? 'list',
  homeFeedProvider: json['homeFeedProvider'] as String?,
  homeShortcuts:
      (json['homeShortcuts'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const ['shuffle', 'equalizer', 'listeningStats', 'networkStorage'],
  homeContinueListening: json['homeContinueListening'] as bool? ?? true,
  homeRecommendations: json['homeRecommendations'] as bool? ?? true,
  homeLayout: json['homeLayout'] == null
      ? const HomeLayout()
      : homeLayoutFromJson(json['homeLayout']),
  outsideLook: json['outsideLook'] == null
      ? const OutsideLook()
      : outsideLookFromJson(json['outsideLook']),
  lockPlayer: json['lockPlayer'] == null
      ? const LockPlayerLook()
      : lockPlayerFromJson(json['lockPlayer']),
  libraryLayout: json['libraryLayout'] == null
      ? const LibraryLayout()
      : libraryLayoutFromJson(json['libraryLayout']),
  selectionBarOrder:
      (json['selectionBarOrder'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const [],
  separateSingles: json['separateSingles'] as bool? ?? false,
  singleFilenameFormat:
      json['singleFilenameFormat'] as String? ?? '{title} - {artist}',
  albumFolderStructure:
      json['albumFolderStructure'] as String? ?? 'artist_album',
  startupTab:
      $enumDecodeNullable(
        _$StartupTabEnumMap,
        json['startupTab'],
        unknownValue: StartupTab.home,
      ) ??
      StartupTab.home,
  showExtensionStore: json['showExtensionStore'] as bool? ?? true,
  autoUpdateExtensions: json['autoUpdateExtensions'] as bool? ?? true,
  heroAnimationsEnabled: json['heroAnimationsEnabled'] as bool? ?? true,
  performanceMode: json['performanceMode'] as bool? ?? true,
  forceBackdropBlur: json['forceBackdropBlur'] as bool? ?? false,
  hideStatusBar: json['hideStatusBar'] as bool? ?? false,
  seasonalDecoration: json['seasonalDecoration'] as bool? ?? true,
  desktopSongsTable: json['desktopSongsTable'] as bool? ?? true,
  mornyeSongFormat: json['mornyeSongFormat'] as bool? ?? false,
  desktopPlayerExpanded: json['desktopPlayerExpanded'] as bool? ?? false,
  borderlessTitleBarAutoHide:
      $enumDecodeNullable(
        _$BorderlessTitleBarAutoHideEnumMap,
        json['borderlessTitleBarAutoHide'],
        unknownValue: BorderlessTitleBarAutoHide.nowPlaying,
      ) ??
      BorderlessTitleBarAutoHide.nowPlaying,
  desktopCloseBehavior:
      $enumDecodeNullable(
        _$DesktopCloseBehaviorEnumMap,
        json['desktopCloseBehavior'],
        unknownValue: DesktopCloseBehavior.quit,
      ) ??
      DesktopCloseBehavior.quit,
  interfaceScale: json['interfaceScale'] == null
      ? 1
      : interfaceScaleFromJson(json['interfaceScale']),
  animationSpeed: json['animationSpeed'] == null
      ? 1
      : animationSpeedFromJson(json['animationSpeed']),
  animationChoice:
      $enumDecodeNullable(
        _$AnimationChoiceEnumMap,
        json['animationChoice'],
        unknownValue: AnimationChoice.automatic,
      ) ??
      AnimationChoice.automatic,
  animationsOff: json['animationsOff'] == null
      ? const {}
      : motionAreasFromJson(json['animationsOff']),
  extensionVerificationBrowserMode:
      json['extensionVerificationBrowserMode'] as String? ?? 'in_app_first',
  locale: json['locale'] as String? ?? 'system',
  lyricsMode: json['lyricsMode'] as String? ?? 'embed',
  keepScreenOnLyrics: json['keepScreenOnLyrics'] as bool? ?? true,
  lockScreenLyrics: json['lockScreenLyrics'] as bool? ?? false,
  lockScreenLyricsPreference:
      $enumDecodeNullable(
        _$LockScreenLyricsPreferenceEnumMap,
        json['lockScreenLyricsPreference'],
        unknownValue: LockScreenLyricsPreference.original,
      ) ??
      LockScreenLyricsPreference.original,
  lockScreenLyricsKeepTitle:
      json['lockScreenLyricsKeepTitle'] as bool? ?? false,
  lockScreenLyricsInNotification:
      json['lockScreenLyricsInNotification'] as bool? ?? false,
  lockScreenLyricsInWidget: json['lockScreenLyricsInWidget'] as bool? ?? false,
  motionArtworkEnabled: json['motionArtworkEnabled'] as bool? ?? true,
  fullScreenMotionArtwork: json['fullScreenMotionArtwork'] as bool? ?? false,
  hideStatusBarInFullScreenMotion:
      json['hideStatusBarInFullScreenMotion'] as bool? ?? false,
  saveMotionArtworkFile: json['saveMotionArtworkFile'] as bool? ?? false,
  saveFolderCover: json['saveFolderCover'] as bool? ?? false,
  folderCoverMaxDimension:
      (json['folderCoverMaxDimension'] as num?)?.toInt() ?? 0,
  removeEmptyFolders: json['removeEmptyFolders'] as bool? ?? true,
  listeningStatisticsEnabled:
      json['listeningStatisticsEnabled'] as bool? ?? true,
  autoConvertDownloads: json['autoConvertDownloads'] as bool? ?? false,
  redownloadFakeHiRes: json['redownloadFakeHiRes'] as bool? ?? false,
  autoConvertFormat: json['autoConvertFormat'] as String? ?? 'mp3',
  autoConvertBitrate: json['autoConvertBitrate'] as String? ?? '320k',
  autoConvertMaxBitDepth:
      (json['autoConvertMaxBitDepth'] as num?)?.toInt() ?? 16,
  autoConvertMaxSampleRate:
      (json['autoConvertMaxSampleRate'] as num?)?.toInt() ?? 48000,
  autoConvertSmartDither: json['autoConvertSmartDither'] as bool? ?? true,
  autoConvertSmartDitherHighPass:
      json['autoConvertSmartDitherHighPass'] as bool? ?? false,
  useAllFilesAccess: json['useAllFilesAccess'] as bool? ?? false,
  autoExportFailedDownloads:
      json['autoExportFailedDownloads'] as bool? ?? false,
  downloadNetworkMode: json['downloadNetworkMode'] as String? ?? 'any',
  networkCompatibilityMode: json['networkCompatibilityMode'] as bool? ?? false,
  allowLocalNetwork: json['allowLocalNetwork'] as bool? ?? false,
  songLinkRegion: json['songLinkRegion'] as String? ?? 'US',
  nativeDownloadWorkerEnabled:
      json['nativeDownloadWorkerEnabled'] as bool? ?? false,
  concurrentDownloads: (json['concurrentDownloads'] as num?)?.toInt() ?? 1,
  localLibraryEnabled: json['localLibraryEnabled'] as bool? ?? false,
  localLibraryPath: json['localLibraryPath'] as String? ?? '',
  localLibraryBookmark: json['localLibraryBookmark'] as String? ?? '',
  localLibraryShowDuplicates:
      json['localLibraryShowDuplicates'] as bool? ?? true,
  localLibraryAutoScan: json['localLibraryAutoScan'] as String? ?? 'off',
  linkHideDisconnectedSongs: json['linkHideDisconnectedSongs'] as bool? ?? true,
  hasCompletedTutorial: json['hasCompletedTutorial'] as bool? ?? false,
  lyricsProviders:
      (json['lyricsProviders'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const ['apple_music', 'lrcred', 'mornye_lyrics', 'lyricsplus', 'lrclib'],
  lyricsPreferBestTiming: json['lyricsPreferBestTiming'] as bool? ?? true,
  lyricsMultiPersonWordByWord:
      json['lyricsMultiPersonWordByWord'] as bool? ?? true,
  lyricsAppleElrcWordSync: json['lyricsAppleElrcWordSync'] as bool? ?? true,
  lyricsAiProvider: json['lyricsAiProvider'] as String? ?? 'openai',
  lyricsAiBaseUrl: json['lyricsAiBaseUrl'] as String? ?? '',
  lyricsAiModel: json['lyricsAiModel'] as String? ?? '',
  lyricsTranslationLanguage: json['lyricsTranslationLanguage'] as String? ?? '',
  lyricsTranslationSecondLanguage:
      json['lyricsTranslationSecondLanguage'] as String? ?? '',
  lyricsAiInstruction: json['lyricsAiInstruction'] as String? ?? '',
  lyricsAutoTranslate: json['lyricsAutoTranslate'] as bool? ?? false,
  lyricsAiRomanize: json['lyricsAiRomanize'] as bool? ?? true,
  lyricsRomanize: readLyricsRomanize(json, 'lyricsRomanize') as bool? ?? true,
  lyricsRomanizedMainLine: json['lyricsRomanizedMainLine'] as bool? ?? false,
  lyricsAiWordSync: json['lyricsAiWordSync'] as bool? ?? false,
  lyricsTimeWords: json['lyricsTimeWords'] as bool? ?? false,
  lyricsTranslationSaveTo: json['lyricsTranslationSaveTo'] == null
      ? lyricsTranslationSaveToSongFile
      : lyricsTranslationSaveToFromJson(json['lyricsTranslationSaveTo']),
  lyricsTranslationAutoSave:
      json['lyricsTranslationAutoSave'] as bool? ?? false,
  lyricsTranslateDownloads: json['lyricsTranslateDownloads'] as bool? ?? false,
  lastSeenVersion: json['lastSeenVersion'] as String? ?? '',
  deduplicateDownloads: json['deduplicateDownloads'] as bool? ?? true,
  allowQualityVariants: json['allowQualityVariants'] as bool? ?? false,
  saveDownloadHistory: json['saveDownloadHistory'] as bool? ?? true,
  playerMode: json['playerMode'] as String? ?? 'internal',
  playerShowPronunciation: json['playerShowPronunciation'] as bool? ?? true,
  playerShowTranslation: json['playerShowTranslation'] as bool? ?? true,
  playerShowVolume: json['playerShowVolume'] as bool? ?? true,
  playerShowLyricSnippet: json['playerShowLyricSnippet'] as bool? ?? false,
  playerLyricSnippetTranslation:
      json['playerLyricSnippetTranslation'] as bool? ?? false,
);

Map<String, dynamic> _$AppSettingsToJson(
  AppSettings instance,
) => <String, dynamic>{
  'defaultService': instance.defaultService,
  'audioQuality': instance.audioQuality,
  'filenameFormat': instance.filenameFormat,
  'downloadDirectory': instance.downloadDirectory,
  'networkDownloadFolder': instance.networkDownloadFolder,
  'networkDownloadLabel': instance.networkDownloadLabel,
  'downloadDirectoryBookmark': instance.downloadDirectoryBookmark,
  'storageMode': instance.storageMode,
  'downloadTreeUri': instance.downloadTreeUri,
  'autoFallback': instance.autoFallback,
  'embedMetadata': instance.embedMetadata,
  'excludedDownloadTags': instance.excludedDownloadTags,
  'embeddedCoverMaxDimension': instance.embeddedCoverMaxDimension,
  'artistTagMode': instance.artistTagMode,
  'metadataSeparators': instance.metadataSeparators.toJson(),
  'embedLyrics': instance.embedLyrics,
  'embedReplayGain': instance.embedReplayGain,
  'playbackNormalization': instance.playbackNormalization,
  'playbackNormalizationPreamp': instance.playbackNormalizationPreamp,
  'playbackNormalizationMode': instance.playbackNormalizationMode,
  'playbackNormalizationAutomatic': instance.playbackNormalizationAutomatic,
  'playbackNormalizationBoost': instance.playbackNormalizationBoost,
  'playbackGain': instance.playbackGain,
  'confirmLoudVolume': instance.confirmLoudVolume,
  'loudVolumeLevel': instance.loudVolumeLevel,
  'pauseOnMute': instance.pauseOnMute,
  'pauseOnSleep': instance.pauseOnSleep,
  'headphoneResume': instance.headphoneResume,
  'shuffleLibraryWhenEmpty': instance.shuffleLibraryWhenEmpty,
  'stopWhenClearedFromRecents': instance.stopWhenClearedFromRecents,
  'gaplessPlayback': instance.gaplessPlayback,
  'autoMix': instance.autoMix,
  'autoMixDuration': instance.autoMixDuration,
  'autoMixEffect': _$AutoMixEffectEnumMap[instance.autoMixEffect]!,
  'autoMixSpeed': instance.autoMixSpeed,
  'autoMixPitch': instance.autoMixPitch,
  'autoMixEcho': instance.autoMixEcho,
  'autoMixLowPass': instance.autoMixLowPass,
  'autoMixMatching': _$AutoMixMatchingEnumMap[instance.autoMixMatching]!,
  'autoMixAlbumsStraight': instance.autoMixAlbumsStraight,
  'playbackSpeed': instance.playbackSpeed,
  'playbackKeepPitch': instance.playbackKeepPitch,
  'playbackPitch': instance.playbackPitch,
  'skipBackSeconds': instance.skipBackSeconds,
  'skipForwardSeconds': instance.skipForwardSeconds,
  'resumeRewind': instance.resumeRewind,
  'showRadioTab': instance.showRadioTab,
  'podcastAutoRefresh': instance.podcastAutoRefresh,
  'podcastNewEpisodeNotice': instance.podcastNewEpisodeNotice,
  'podcastAutoDownload': instance.podcastAutoDownload,
  'podcastRemovePlayedDownloads': instance.podcastRemovePlayedDownloads,
  'podcastFolder': instance.podcastFolder,
  'podcastFolderLabel': instance.podcastFolderLabel,
  'autoBackupEnabled': instance.autoBackupEnabled,
  'autoBackupFrequency': instance.autoBackupFrequency,
  'autoBackupFolder': instance.autoBackupFolder,
  'autoBackupFolderLabel': instance.autoBackupFolderLabel,
  'autoBackupFolderBookmark': instance.autoBackupFolderBookmark,
  'discordRichPresenceEnabled': instance.discordRichPresenceEnabled,
  'usbBitPerfect': instance.usbBitPerfect,
  'usbDirect': instance.usbDirect,
  'usbDsdOverPcm': instance.usbDsdOverPcm,
  'usbAllowFixedVolume': instance.usbAllowFixedVolume,
  'usbMaxSampleRate': instance.usbMaxSampleRate,
  'usbDitherHighPass': instance.usbDitherHighPass,
  'dapExclusive': instance.dapExclusive,
  'media3Engine': instance.media3Engine,
  'skipSilence': instance.skipSilence,
  'spatialAudio': instance.spatialAudio,
  'windowsDolbyEngine': instance.windowsDolbyEngine,
  'windowsDolbyLoudness': instance.windowsDolbyLoudness,
  'queuePlaysFirst': instance.queuePlaysFirst,
  'queueNoDuplicates': instance.queueNoDuplicates,
  'queueLocked': instance.queueLocked,
  'exclusiveOutput': instance.exclusiveOutput,
  'exclusiveOutputDevice': instance.exclusiveOutputDevice,
  'outputTuning': outputTuningToJson(instance.outputTuning),
  'autoplay': instance.autoplay,
  'autoplayPersonalization': instance.autoplayPersonalization,
  'autoplayRandomness': instance.autoplayRandomness,
  'songAnalysis': instance.songAnalysis,
  'songAnalysisOnlyWhileCharging': instance.songAnalysisOnlyWhileCharging,
  'musicHaptics': instance.musicHaptics,
  'musicHapticsSensitivity': instance.musicHapticsSensitivity,
  'musicHapticsStrength': instance.musicHapticsStrength,
  'playerCoverStyle': instance.playerCoverStyle,
  'playerCoverFade': instance.playerCoverFade,
  'playerCoverWhole': instance.playerCoverWhole,
  'playerMovingBackground': instance.playerMovingBackground,
  'playerCoverSize': instance.playerCoverSize,
  'landscapeLyricsArtwork': instance.landscapeLyricsArtwork,
  'autoHideLyricsControls': instance.autoHideLyricsControls,
  'autoHideLyricsControlsWithAccessibility':
      instance.autoHideLyricsControlsWithAccessibility,
  'compactPlayer': instance.compactPlayer,
  'songMixer': instance.songMixer,
  'songMixerModel': instance.songMixerModel,
  'songMixerSplit': instance.songMixerSplit,
  'songMixerUpright': instance.songMixerUpright,
  'isFirstLaunch': instance.isFirstLaunch,
  'checkForUpdates': instance.checkForUpdates,
  'updateChannel': instance.updateChannel,
  'hasSearchedBefore': instance.hasSearchedBefore,
  'coverSearch': instance.coverSearch,
  'searchStrokeHintSeen': instance.searchStrokeHintSeen,
  'folderOrganization': instance.folderOrganization,
  'folderPathTemplate': instance.folderPathTemplate,
  'createPlaylistFolder': instance.createPlaylistFolder,
  'useAlbumArtistForFolders': instance.useAlbumArtistForFolders,
  'usePrimaryArtistOnly': instance.usePrimaryArtistOnly,
  'filterContributingArtistsInAlbumArtist':
      instance.filterContributingArtistsInAlbumArtist,
  'historyViewMode': instance.historyViewMode,
  'historyFilterMode': instance.historyFilterMode,
  'historySortMode': instance.historySortMode,
  'libraryAlbumSortMode': instance.libraryAlbumSortMode,
  'libraryArtistSort': instance.libraryArtistSort,
  'libraryArtistAlbumSort': instance.libraryArtistAlbumSort,
  'libraryArtistGrouping':
      _$LibraryArtistGroupingEnumMap[instance.libraryArtistGrouping]!,
  'defaultLibraryView': instance.defaultLibraryView,
  'libraryQualityLabelMode': instance.libraryQualityLabelMode,
  'showAlbumTrackFormat': instance.showAlbumTrackFormat,
  'albumTrackTime': _$AlbumTrackTimeEnumMap[instance.albumTrackTime]!,
  'swipeToQueue': instance.swipeToQueue,
  'libraryArtistPictures': instance.libraryArtistPictures,
  'librarySongTap': instance.librarySongTap,
  'askQualityBeforeDownload': instance.askQualityBeforeDownload,
  'enableLogging': instance.enableLogging,
  'useExtensionProviders': instance.useExtensionProviders,
  'downloadFallbackExtensionIds': instance.downloadFallbackExtensionIds,
  'searchProvider': instance.searchProvider,
  'defaultSearchTab': instance.defaultSearchTab,
  'searchViewMode': instance.searchViewMode,
  'homeFeedProvider': instance.homeFeedProvider,
  'homeShortcuts': instance.homeShortcuts,
  'homeContinueListening': instance.homeContinueListening,
  'homeRecommendations': instance.homeRecommendations,
  'homeLayout': instance.homeLayout.toJson(),
  'outsideLook': instance.outsideLook.toJson(),
  'lockPlayer': instance.lockPlayer.toJson(),
  'libraryLayout': instance.libraryLayout.toJson(),
  'selectionBarOrder': instance.selectionBarOrder,
  'separateSingles': instance.separateSingles,
  'singleFilenameFormat': instance.singleFilenameFormat,
  'albumFolderStructure': instance.albumFolderStructure,
  'startupTab': _$StartupTabEnumMap[instance.startupTab]!,
  'showExtensionStore': instance.showExtensionStore,
  'autoUpdateExtensions': instance.autoUpdateExtensions,
  'heroAnimationsEnabled': instance.heroAnimationsEnabled,
  'performanceMode': instance.performanceMode,
  'forceBackdropBlur': instance.forceBackdropBlur,
  'hideStatusBar': instance.hideStatusBar,
  'seasonalDecoration': instance.seasonalDecoration,
  'desktopSongsTable': instance.desktopSongsTable,
  'mornyeSongFormat': instance.mornyeSongFormat,
  'desktopPlayerExpanded': instance.desktopPlayerExpanded,
  'borderlessTitleBarAutoHide':
      _$BorderlessTitleBarAutoHideEnumMap[instance.borderlessTitleBarAutoHide]!,
  'desktopCloseBehavior':
      _$DesktopCloseBehaviorEnumMap[instance.desktopCloseBehavior]!,
  'interfaceScale': instance.interfaceScale,
  'animationSpeed': instance.animationSpeed,
  'animationChoice': _$AnimationChoiceEnumMap[instance.animationChoice]!,
  'animationsOff': motionAreasToJson(instance.animationsOff),
  'extensionVerificationBrowserMode': instance.extensionVerificationBrowserMode,
  'locale': instance.locale,
  'lyricsMode': instance.lyricsMode,
  'keepScreenOnLyrics': instance.keepScreenOnLyrics,
  'lockScreenLyrics': instance.lockScreenLyrics,
  'lockScreenLyricsPreference':
      _$LockScreenLyricsPreferenceEnumMap[instance.lockScreenLyricsPreference]!,
  'lockScreenLyricsKeepTitle': instance.lockScreenLyricsKeepTitle,
  'lockScreenLyricsInNotification': instance.lockScreenLyricsInNotification,
  'lockScreenLyricsInWidget': instance.lockScreenLyricsInWidget,
  'motionArtworkEnabled': instance.motionArtworkEnabled,
  'fullScreenMotionArtwork': instance.fullScreenMotionArtwork,
  'hideStatusBarInFullScreenMotion': instance.hideStatusBarInFullScreenMotion,
  'saveMotionArtworkFile': instance.saveMotionArtworkFile,
  'saveFolderCover': instance.saveFolderCover,
  'folderCoverMaxDimension': instance.folderCoverMaxDimension,
  'removeEmptyFolders': instance.removeEmptyFolders,
  'listeningStatisticsEnabled': instance.listeningStatisticsEnabled,
  'autoConvertDownloads': instance.autoConvertDownloads,
  'redownloadFakeHiRes': instance.redownloadFakeHiRes,
  'autoConvertFormat': instance.autoConvertFormat,
  'autoConvertBitrate': instance.autoConvertBitrate,
  'autoConvertMaxBitDepth': instance.autoConvertMaxBitDepth,
  'autoConvertMaxSampleRate': instance.autoConvertMaxSampleRate,
  'autoConvertSmartDither': instance.autoConvertSmartDither,
  'autoConvertSmartDitherHighPass': instance.autoConvertSmartDitherHighPass,
  'useAllFilesAccess': instance.useAllFilesAccess,
  'autoExportFailedDownloads': instance.autoExportFailedDownloads,
  'downloadNetworkMode': instance.downloadNetworkMode,
  'networkCompatibilityMode': instance.networkCompatibilityMode,
  'allowLocalNetwork': instance.allowLocalNetwork,
  'songLinkRegion': instance.songLinkRegion,
  'nativeDownloadWorkerEnabled': instance.nativeDownloadWorkerEnabled,
  'concurrentDownloads': instance.concurrentDownloads,
  'localLibraryEnabled': instance.localLibraryEnabled,
  'localLibraryPath': instance.localLibraryPath,
  'localLibraryBookmark': instance.localLibraryBookmark,
  'localLibraryShowDuplicates': instance.localLibraryShowDuplicates,
  'localLibraryAutoScan': instance.localLibraryAutoScan,
  'linkHideDisconnectedSongs': instance.linkHideDisconnectedSongs,
  'hasCompletedTutorial': instance.hasCompletedTutorial,
  'lyricsProviders': instance.lyricsProviders,
  'lyricsPreferBestTiming': instance.lyricsPreferBestTiming,
  'lyricsMultiPersonWordByWord': instance.lyricsMultiPersonWordByWord,
  'lyricsAppleElrcWordSync': instance.lyricsAppleElrcWordSync,
  'lyricsAiProvider': instance.lyricsAiProvider,
  'lyricsAiBaseUrl': instance.lyricsAiBaseUrl,
  'lyricsAiModel': instance.lyricsAiModel,
  'lyricsTranslationLanguage': instance.lyricsTranslationLanguage,
  'lyricsTranslationSecondLanguage': instance.lyricsTranslationSecondLanguage,
  'lyricsAiInstruction': instance.lyricsAiInstruction,
  'lyricsAutoTranslate': instance.lyricsAutoTranslate,
  'lyricsAiRomanize': instance.lyricsAiRomanize,
  'lyricsRomanize': instance.lyricsRomanize,
  'lyricsRomanizedMainLine': instance.lyricsRomanizedMainLine,
  'lyricsAiWordSync': instance.lyricsAiWordSync,
  'lyricsTimeWords': instance.lyricsTimeWords,
  'lyricsTranslationSaveTo': instance.lyricsTranslationSaveTo,
  'lyricsTranslationAutoSave': instance.lyricsTranslationAutoSave,
  'lyricsTranslateDownloads': instance.lyricsTranslateDownloads,
  'lastSeenVersion': instance.lastSeenVersion,
  'deduplicateDownloads': instance.deduplicateDownloads,
  'allowQualityVariants': instance.allowQualityVariants,
  'saveDownloadHistory': instance.saveDownloadHistory,
  'playerMode': instance.playerMode,
  'playerShowPronunciation': instance.playerShowPronunciation,
  'playerShowTranslation': instance.playerShowTranslation,
  'playerShowVolume': instance.playerShowVolume,
  'playerShowLyricSnippet': instance.playerShowLyricSnippet,
  'playerLyricSnippetTranslation': instance.playerLyricSnippetTranslation,
};

const _$AutoMixEffectEnumMap = {
  AutoMixEffect.auto: 'auto',
  AutoMixEffect.crossfade: 'crossfade',
  AutoMixEffect.muffled: 'muffled',
  AutoMixEffect.echo: 'echo',
  AutoMixEffect.pitch: 'pitch',
  AutoMixEffect.custom: 'custom',
};

const _$AutoMixMatchingEnumMap = {
  AutoMixMatching.standard: 'standard',
  AutoMixMatching.more: 'more',
  AutoMixMatching.most: 'most',
};

const _$LibraryArtistGroupingEnumMap = {
  LibraryArtistGrouping.album: 'album',
  LibraryArtistGrouping.track: 'track',
  LibraryArtistGrouping.all: 'all',
};

const _$AlbumTrackTimeEnumMap = {
  AlbumTrackTime.compact: 'compact',
  AlbumTrackTime.padded: 'padded',
  AlbumTrackTime.hidden: 'hidden',
};

const _$StartupTabEnumMap = {
  StartupTab.home: 'home',
  StartupTab.search: 'search',
  StartupTab.library: 'library',
  StartupTab.radio: 'radio',
};

const _$BorderlessTitleBarAutoHideEnumMap = {
  BorderlessTitleBarAutoHide.never: 'never',
  BorderlessTitleBarAutoHide.nowPlaying: 'nowPlaying',
  BorderlessTitleBarAutoHide.always: 'always',
};

const _$DesktopCloseBehaviorEnumMap = {
  DesktopCloseBehavior.quit: 'quit',
  DesktopCloseBehavior.whileActive: 'whileActive',
  DesktopCloseBehavior.always: 'always',
};

const _$AnimationChoiceEnumMap = {
  AnimationChoice.automatic: 'automatic',
  AnimationChoice.all: 'all',
  AnimationChoice.custom: 'custom',
};

const _$LockScreenLyricsPreferenceEnumMap = {
  LockScreenLyricsPreference.original: 'original',
  LockScreenLyricsPreference.romanization: 'romanization',
  LockScreenLyricsPreference.translation: 'translation',
};
