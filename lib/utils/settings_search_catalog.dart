import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/services/app_icon_service.dart';
import 'package:mornye/services/desktop_holiday_icon.dart';
import 'package:mornye/services/spatial_audio.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/exclusive_output_labels.dart';

/// A control or submenu that can be discovered from the root Settings search.
///
/// The catalog contains only presentation metadata. The owning settings page
/// remains responsible for reading and changing the actual setting value.
class SettingsSearchEntry {
  SettingsSearchEntry({
    required this.icon,
    required this.title,
    this.subtitle,
    this.keywords = const [],
    String? targetLabel,
  }) : targetLabel = targetLabel ?? title;

  final IconData icon;
  final String title;
  final String? subtitle;
  final List<String> keywords;

  /// Label of the actual destination widget. Usually the result title, but a
  /// hidden or toolbar-only action may point at its nearest visible section.
  final String targetLabel;

  // The same localized entry is searched once per keystroke.
  late final _searchText = SettingsSearchQuery.normalize([
    title,
    ?subtitle,
    ...keywords,
  ]);

  bool matches(SettingsSearchQuery query) => query.matches(_searchText);
}

/// Normalizes the query once per keystroke, rather than once for every entry.
class SettingsSearchQuery {
  SettingsSearchQuery(String value)
    : terms = value
          .trim()
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((term) => term.isNotEmpty)
          .toList(growable: false);

  final List<String> terms;

  bool get isEmpty => terms.isEmpty;

  static String normalize(Iterable<String> values) =>
      values.join(' ').toLowerCase();

  bool matches(String normalizedText) => terms.every(normalizedText.contains);
}

/// Localized index of controls found inside every first-level settings page.
class SettingsSearchCatalog {
  /// Without [builtInPlayer] (another app plays the music) the entries that
  /// only shape the built-in player are left out, as their pages hide them.
  /// [mornye] false leaves out the rows only the Mornye style shows, true
  /// those only Material shows; null keeps both. [holidaySeason] lists the
  /// holiday snow's switch, [performanceMode] the one for phones that take
  /// hints about their processor, [songMixer] the one for systems that take
  /// songs apart. Without [classicPlayer] what is said of its cover leads to
  /// the player's design, where the cover is set then.
  SettingsSearchCatalog(
    AppLocalizations l10n, {
    bool androidAudio = false,
    bool builtInPlayer = true,
    bool showsRadioTab = false,
    bool holidaySeason = false,
    bool performanceMode = false,
    bool songMixer = false,
    bool classicPlayer = true,
    bool? mornye,
  }) : extensions = [
         SettingsSearchEntry(
           icon: Icons.low_priority,
           title: l10n.extensionsDownloadPriority,
           subtitle: l10n.extensionsDownloadPrioritySubtitle,
           keywords: const ['provider order', 'service order'],
         ),
         SettingsSearchEntry(
           icon: Icons.alt_route,
           title: l10n.extensionsFallbackTitle,
           subtitle: l10n.extensionsFallbackSubtitle,
           keywords: const ['provider fallback'],
         ),
         SettingsSearchEntry(
           icon: Icons.manage_search,
           title: l10n.extensionsMetadataPriority,
           subtitle: l10n.extensionsMetadataPrioritySubtitle,
           keywords: const ['metadata provider order'],
         ),
         SettingsSearchEntry(
           icon: Icons.search,
           title: l10n.extensionsSearchProvider,
           subtitle: l10n.extensionsSearchProviderDescription,
           keywords: const ['home search source'],
         ),
         SettingsSearchEntry(
           icon: Icons.explore_outlined,
           title: l10n.extensionsHomeFeedProvider,
           subtitle: l10n.extensionsHomeFeedDescription,
           keywords: const ['home provider', 'feed source'],
         ),
         SettingsSearchEntry(
           icon: Icons.add,
           title: l10n.extensionsInstallButton,
           keywords: const ['add plugin', 'import extension'],
         ),
       ],
       appearance = _forPlayer(
         builtInPlayer,
         {l10n.homeContinueListening},
         [
           SettingsSearchEntry(
             icon: Icons.palette_outlined,
             title: l10n.appearanceStyle,
             subtitle: 'Material, Cupertino',
             keywords: const ['style', 'look', 'design', 'mornye'],
           ),
           if (mornye != false)
             SettingsSearchEntry(
               icon: Icons.rounded_corner,
               title: l10n.appearanceGlassOutlines,
               subtitle: l10n.appearanceGlassOutlinesSubtitle,
               keywords: const [
                 'mornye',
                 'liquid glass',
                 'border',
                 'rim',
                 'outline',
               ],
             ),
           if (mornye != true)
             SettingsSearchEntry(
               icon: Icons.wallpaper,
               title: l10n.appearanceDynamicColor,
               subtitle: l10n.appearanceDynamicColorSubtitle,
               keywords: const ['material you', 'system color'],
             ),
           if (mornye != true) ...[
             SettingsSearchEntry(
               icon: Icons.palette_outlined,
               title: l10n.appearancePalette,
               subtitle:
                   '${l10n.appearancePaletteCalm}, '
                   '${l10n.appearancePaletteVibrant}, '
                   '${l10n.appearancePaletteExpressive}, '
                   '${l10n.appearancePaletteFaithful}',
               keywords: const ['scheme', 'color style'],
             ),
             SettingsSearchEntry(
               icon: Icons.colorize,
               title: l10n.appearanceOwnColor,
               subtitle: l10n.appearanceColorCode,
               keywords: const [
                 'hex',
                 'rgb',
                 'custom color',
                 'accent',
                 'black and white',
                 'monochrome',
               ],
             ),
           ],
           SettingsSearchEntry(
             icon: Icons.color_lens_outlined,
             title: l10n.sectionColor,
             keywords: const ['palette', 'seed color', 'accent'],
           ),
           if (AppIconService.platformOffers)
             SettingsSearchEntry(
               icon: Icons.apps_outlined,
               title: l10n.appIconTitle,
               subtitle: l10n.appIconMatchColor,
               keywords: const ['launcher', 'logo', 'home screen'],
             ),
           SettingsSearchEntry(
             icon: Icons.contrast,
             title: l10n.sectionTheme,
             subtitle:
                 '${l10n.appearanceThemeSystem}, ${l10n.appearanceThemeLight}, '
                 '${l10n.appearanceThemeDark}',
             keywords: const ['light mode', 'dark mode'],
           ),
           if (mornye != true)
             SettingsSearchEntry(
               icon: Icons.light_mode_outlined,
               title: l10n.appearanceSoftLightBackground,
               subtitle: l10n.appearanceSoftLightBackgroundSubtitle,
               keywords: const ['light mode', 'off-white', 'dim', 'material'],
             ),
           // A Mornye phone is black in the dark already.
           if (mornye != true || isDesktopPlatform)
             SettingsSearchEntry(
               icon: Icons.brightness_2,
               title: l10n.appearanceAmoledDark,
               subtitle: l10n.appearanceAmoledDarkSubtitle,
               keywords: const ['black theme', 'oled'],
             ),
           SettingsSearchEntry(
             icon: Icons.font_download_outlined,
             title: l10n.appearanceUseSystemFont,
             subtitle: l10n.appearanceUseSystemFontSubtitle,
             keywords: const ['font', 'typeface', 'typography', 'system font'],
           ),
           SettingsSearchEntry(
             icon: Icons.text_fields,
             title: l10n.appearanceCustomFont,
             subtitle: l10n.appearanceCustomFontSubtitle,
             keywords: const ['font', 'typeface', 'ttf', 'otf'],
           ),
           if (!isAndroidTv)
             SettingsSearchEntry(
               icon: Icons.auto_awesome_motion_outlined,
               title: l10n.appearanceAnimations,
               subtitle: l10n.appearanceAnimationsAllHint,
               keywords: const [
                 'animation',
                 'motion',
                 'effects',
                 'force',
                 'enable all',
                 'turn off',
                 'slow device',
                 'low end',
                 'lag',
                 'performance',
               ],
             ),
           SettingsSearchEntry(
             icon: Icons.animation,
             title: l10n.appearanceHeroAnimations,
             subtitle: l10n.appearanceHeroAnimationsSubtitle,
             keywords: const ['transition', 'motion'],
           ),
           SettingsSearchEntry(
             icon: Icons.speed,
             title: l10n.appearanceAnimationSpeed,
             subtitle: l10n.appearanceAnimationSpeedDescription,
             keywords: const [
               'animation',
               'motion',
               'transition',
               'faster',
               'slower',
             ],
           ),
           if (performanceMode)
             SettingsSearchEntry(
               icon: Icons.bolt_outlined,
               title: l10n.appearancePerformanceMode,
               subtitle: l10n.appearancePerformanceModeSubtitle,
               keywords: const [
                 'smooth',
                 'lag',
                 'fps',
                 '120 hz',
                 'boost',
                 'battery saver',
               ],
             ),
           SettingsSearchEntry(
             icon: Icons.blur_on,
             title: l10n.appearanceForceBlur,
             subtitle: l10n.appearanceForceBlurSubtitle,
             keywords: const ['backdrop blur', 'performance'],
           ),
           SettingsSearchEntry(
             icon: Icons.format_size,
             title: l10n.appearanceInterfaceSize,
             subtitle: l10n.appearanceInterfaceSizeDescription,
             keywords: const ['scale', 'zoom', 'ui size', 'density'],
           ),
           if (isDesktopPlatform) ...[
             SettingsSearchEntry(
               icon: Icons.desktop_windows_outlined,
               title: l10n.desktopWindowMode,
               subtitle:
                   '${l10n.desktopWindowed}, ${l10n.desktopWindowFullscreen}, '
                   '${l10n.desktopWindowBorderless}',
               keywords: const ['fullscreen', 'borderless', 'F11'],
             ),
             SettingsSearchEntry(
               icon: Icons.close_fullscreen,
               title: l10n.desktopCloseBehavior,
               subtitle: l10n.desktopCloseHint,
               keywords: [
                 l10n.desktopCloseWhileActive,
                 l10n.desktopCloseAlways,
                 l10n.updateQuitApp,
                 'system tray',
                 'background',
                 'minimize',
                 'menu bar',
               ],
             ),
             SettingsSearchEntry(
               icon: Icons.vertical_align_top,
               title: l10n.desktopTitleBarAutoHide,
               subtitle: l10n.desktopTitleBarAutoHideHint,
               keywords: [
                 l10n.desktopWindowBorderless,
                 l10n.nowPlayingTitle,
                 'borderless',
                 'title bar',
                 'auto hide',
                 'window controls',
               ],
             ),
             // The Mornye capsule always has its full width.
             if (mornye != true && builtInPlayer)
               SettingsSearchEntry(
                 icon: Icons.width_full_outlined,
                 title: l10n.desktopPlayerExpanded,
                 subtitle: l10n.desktopPlayerExpandedHint,
                 keywords: const [
                   'player bar',
                   'always open',
                   'collapse',
                   'shrink',
                   'controls',
                 ],
               ),
           ],
           if (!isDesktopPlatform)
             SettingsSearchEntry(
               icon: Icons.fullscreen,
               title: l10n.appearanceHideStatusBar,
               subtitle: l10n.appearanceHideStatusBarSubtitle,
               keywords: const [
                 'status bar',
                 'fullscreen',
                 'immersive',
                 'clock',
                 'notifications',
               ],
             ),
           if (holidaySeason && desktopHolidayIconOffered)
             SettingsSearchEntry(
               icon: Icons.ac_unit,
               title: l10n.appearanceHolidayIcon,
               subtitle: l10n.appearanceHolidayIconSubtitle,
               keywords: const ['christmas', 'holiday', 'dock', 'taskbar'],
             ),
           // Only Material on a phone or a tablet lets it snow.
           if (holidaySeason &&
               mornye != true &&
               !isAndroidTv &&
               !isDesktopPlatform)
             SettingsSearchEntry(
               icon: Icons.ac_unit,
               title: l10n.appearanceSeasonalDecoration,
               subtitle: l10n.appearanceSeasonalDecorationSubtitle,
               keywords: const [
                 'christmas',
                 'holiday',
                 'snow',
                 'snowfall',
                 'winter',
               ],
             ),
           SettingsSearchEntry(
             icon: Icons.play_circle_outline,
             title: l10n.homeContinueListening,
             subtitle: l10n.appearanceContinueListeningSubtitle,
             keywords: const ['home', 'resume', 'last song', 'hide'],
           ),
           SettingsSearchEntry(
             icon: Icons.auto_awesome_outlined,
             title: l10n.homeRecommendedForYou,
             subtitle: l10n.appearanceRecommendationsSubtitle,
             keywords: const ['home', 'suggestions', 'discover'],
           ),
           SettingsSearchEntry(
             icon: Icons.tune,
             title: l10n.homeEdit,
             subtitle: l10n.homeEditSubtitle,
             keywords: const [
               'home',
               'layout',
               'reorder',
               'order',
               'hide',
               'sections',
               'customize',
             ],
           ),
           // Mornye and TV keep the Search they had.
           if (mornye != true && !isAndroidTv)
             SettingsSearchEntry(
               icon: Icons.manage_search,
               title: l10n.appearanceCoverSearch,
               subtitle: l10n.appearanceCoverSearchHint,
               keywords: [
                 l10n.mornyeSearch,
                 'search',
                 'sleeves',
                 'results',
                 'covers',
                 'stack',
               ],
             ),
           SettingsSearchEntry(
             icon: Icons.language,
             title: l10n.appearanceLanguage,
             keywords: const ['locale', 'translation'],
           ),
           SettingsSearchEntry(
             icon: Icons.grid_view_outlined,
             title: l10n.appearanceHistoryView,
             subtitle:
                 '${l10n.appearanceHistoryViewList}, '
                 '${l10n.appearanceHistoryViewGrid}',
             keywords: const ['layout', 'list', 'grid'],
           ),
           // The Material selection bar's buttons; Mornye shows them all.
           if (mornye != true && !isAndroidTv)
             SettingsSearchEntry(
               icon: Icons.tune,
               title: l10n.selectionButtonsTitle,
               subtitle: l10n.selectionButtonsSubtitle,
               keywords: const [
                 'selection',
                 'select',
                 'bar',
                 'actions',
                 'buttons',
                 'more',
                 'customize',
               ],
             ),
         ],
       ),
       library = _forPlayer(
         builtInPlayer,
         {l10n.swipeToQueue},
         [
           SettingsSearchEntry(
             icon: Icons.grid_view_rounded,
             title: l10n.libraryDefaultView,
             keywords: const ['library tab', 'default page'],
           ),
           SettingsSearchEntry(
             icon: Icons.graphic_eq_rounded,
             title: l10n.trackAudioQuality,
             keywords: const [
               'quality label',
               'bitrate',
               'bit depth',
               'file format',
               'codec',
               'flac',
               'mp3',
               'kbps',
               'simple',
               'lossless',
               'hi-res',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.audio_file_outlined,
             title: l10n.albumTrackFormatSetting,
             keywords: const ['album', 'format', 'flac', 'codec'],
           ),
           SettingsSearchEntry(
             icon: Icons.timer_outlined,
             title: l10n.albumTrackDurationSetting,
             keywords: const ['album', 'time', 'duration', 'length'],
           ),
           if (!isDesktopPlatform && !isAndroidTv)
             SettingsSearchEntry(
               icon: Icons.queue_music,
               title: l10n.swipeToQueue,
               subtitle: l10n.swipeToQueueSubtitle,
               keywords: const ['gesture', 'play next', 'add to queue'],
             ),
           SettingsSearchEntry(
             icon: Icons.play_circle_outline,
             title: l10n.librarySongTap,
             subtitle: '${l10n.tooltipPlay}, ${l10n.nowPlayingDetails}',
             keywords: const [
               'tap',
               'click',
               'info',
               'metadata',
               'song details',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.library_music_outlined,
             title: l10n.libraryEnableLocalLibrary,
             subtitle: l10n.libraryEnableLocalLibrarySubtitle,
             keywords: const ['local music'],
           ),
           SettingsSearchEntry(
             icon: Icons.create_new_folder_outlined,
             title: l10n.libraryAddFolder,
             subtitle: l10n.libraryAddFolderSubtitle,
             keywords: const ['library folder', 'local path', 'scan folder'],
           ),
           SettingsSearchEntry(
             icon: Icons.content_copy_outlined,
             title: l10n.libraryShowDuplicateIndicator,
             subtitle: l10n.libraryShowDuplicateIndicatorSubtitle,
             keywords: const ['duplicate badge'],
           ),
           SettingsSearchEntry(
             icon: Icons.groups_outlined,
             title: l10n.libraryArtistGrouping,
             keywords: [
               l10n.trackAlbumArtist,
               l10n.libraryTrackArtist,
               l10n.libraryAllArtistCredits,
               'various artists',
               'compilation',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.account_circle_outlined,
             title: l10n.libraryArtistPictures,
             subtitle: l10n.libraryArtistPicturesDescription,
             keywords: const [
               'artist',
               'picture',
               'photo',
               'image',
               'portrait',
               'avatar',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.difference_outlined,
             title: l10n.libraryReviewDuplicates,
             subtitle: l10n.libraryReviewDuplicatesSubtitle,
             keywords: const ['duplicate songs'],
           ),
           SettingsSearchEntry(
             icon: Icons.autorenew_rounded,
             title: l10n.libraryAutoScan,
             keywords: const ['automatic scan', 'daily', 'weekly'],
           ),
           SettingsSearchEntry(
             icon: Icons.refresh,
             title: l10n.libraryScan,
             subtitle: l10n.libraryScanSubtitle,
             keywords: const ['rescan', 'refresh music'],
           ),
           SettingsSearchEntry(
             icon: Icons.sync,
             title: l10n.libraryForceFullScan,
             subtitle: l10n.libraryForceFullScanSubtitle,
             keywords: const ['rescan all'],
           ),
           SettingsSearchEntry(
             icon: Icons.travel_explore,
             title: l10n.libraryReEnrichAll,
             subtitle: l10n.libraryReEnrichAllSubtitle,
             keywords: const [
               're-enrich',
               'reenrich',
               'metadata',
               'tags',
               'retag',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.image_search_outlined,
             title: l10n.libraryFindArtwork,
             subtitle: l10n.libraryFindArtworkSubtitle,
             keywords: const [
               'album art',
               'cover',
               'artwork',
               'animated cover',
               'motion cover',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.cleaning_services_outlined,
             title: l10n.libraryCleanupMissingFiles,
             subtitle: l10n.libraryCleanupMissingFilesSubtitle,
             keywords: const ['remove missing'],
           ),
           SettingsSearchEntry(
             icon: Icons.manage_search,
             title: l10n.libraryFindMovedDownloads,
             subtitle: l10n.libraryFindMovedDownloadsSubtitle,
             keywords: const [
               'moved files',
               'relink',
               'resync',
               'missing files',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.delete_outline,
             title: l10n.libraryClear,
             subtitle: l10n.libraryClearSubtitle,
             keywords: const ['reset local library'],
           ),
         ],
       ),
       playback = _playerChoiceOnly(
         builtInPlayer,
         {l10n.libraryExternalPlayer, l10n.libraryBuiltInPreviewPlayer},
         [
           SettingsSearchEntry(
             icon: Icons.history_rounded,
             title: 'Last.fm',
             subtitle: l10n.lastfmDescription,
             keywords: const [
               'lastfm',
               'scrobble',
               'scrobbling',
               'now playing',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.history_rounded,
             title: 'Libre.fm',
             subtitle: l10n.scrobbleServiceDescription('Libre.fm'),
             keywords: const ['librefm', 'libre fm', 'scrobble', 'scrobbling'],
           ),
           SettingsSearchEntry(
             icon: Icons.history_rounded,
             title: 'ListenBrainz',
             subtitle: l10n.scrobbleServiceDescription('ListenBrainz'),
             keywords: const [
               'listenbrainz',
               'listen brainz',
               'musicbrainz',
               'scrobble',
               'scrobbling',
               'listens',
               'token',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.equalizer,
             title: l10n.equalizerTitle,
             subtitle: l10n.equalizerDescription,
             keywords: const [
               'eq',
               'equalizer',
               'bass',
               'treble',
               'preamp',
               'compressor',
               'limiter',
               'per output',
               'autoeq',
               'headphones',
               'earbuds',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.speed_outlined,
             title: l10n.playbackTempoTitle,
             subtitle: l10n.playbackTempoDescription,
             keywords: const [
               'speed',
               'tempo',
               'pitch',
               'key',
               'semitone',
               'faster',
               'slower',
               'nightcore',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.playlist_play_rounded,
             title: l10n.autoplayFromLibrary,
             subtitle: l10n.autoplayDescription,
             keywords: const ['autoplay', 'queue', 'recommendation'],
           ),
           SettingsSearchEntry(
             icon: Icons.shuffle_rounded,
             title: l10n.autoplayRandomness,
             subtitle: l10n.autoplayRandomnessDescription,
             keywords: const [
               'random',
               'variety',
               'repeat',
               'recent',
               'shuffle',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.auto_awesome_outlined,
             title: l10n.autoplayPersonalization,
             subtitle: l10n.autoplayPersonalizationDescription,
             keywords: const ['machine learning', 'recommendation', 'personal'],
           ),
           // Shown under the switch once there is something to measure.
           SettingsSearchEntry(
             icon: Icons.insights_outlined,
             title: l10n.suggestionOutcomesTitle,
             keywords: const ['mix', 'recommendation', 'skipped', 'statistics'],
             targetLabel: l10n.autoplayPersonalization,
           ),
           SettingsSearchEntry(
             icon: Icons.multitrack_audio,
             title: l10n.songAnalysis,
             subtitle: l10n.songAnalysisDescription,
             keywords: const ['sound', 'tempo', 'bpm', 'key', 'recommendation'],
           ),
           SettingsSearchEntry(
             icon: Icons.queue_music,
             title: l10n.queuePlaysFirst,
             subtitle: l10n.queuePlaysFirstDescription,
             keywords: const [
               'queue',
               'add to queue',
               'play next',
               'order',
               'priority',
               'after',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.playlist_remove,
             title: l10n.queueNoDuplicates,
             subtitle: l10n.queueNoDuplicatesDescription,
             keywords: const [
               'duplicate',
               'queue',
               'twice',
               'play next',
               'once',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.lock_outline,
             title: l10n.queueLock,
             subtitle: l10n.queueLockDescription,
             keywords: const [
               'lock',
               'queue',
               'reorder',
               'swipe',
               'accidental',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.replay,
             title: l10n.settingsSkipBack,
             subtitle: l10n.settingsSkipBackSubtitle,
             keywords: const ['podcast', 'audiobook', 'rewind', 'seconds'],
           ),
           SettingsSearchEntry(
             icon: Icons.forward_30,
             title: l10n.settingsSkipForward,
             subtitle: l10n.settingsSkipForwardSubtitle,
             keywords: const ['podcast', 'audiobook', 'seconds'],
           ),
           SettingsSearchEntry(
             icon: Icons.history,
             title: l10n.settingsResumeRewind,
             subtitle: l10n.settingsResumeRewindSubtitle,
             keywords: const ['podcast', 'audiobook', 'resume'],
           ),
           SettingsSearchEntry(
             icon: Icons.insights_outlined,
             title: l10n.listeningStats,
             subtitle: l10n.listeningStatsDescription,
             keywords: const ['wrapped', 'statistics', 'listening', 'stats'],
           ),
           SettingsSearchEntry(
             icon: Icons.motion_photos_on_outlined,
             title: l10n.motionArtwork,
             subtitle: l10n.motionArtworkDescription,
             keywords: const ['canvas', 'video', 'animation'],
           ),
           SettingsSearchEntry(
             icon: Icons.folder_outlined,
             title: l10n.trackArtworkFolder,
             subtitle: l10n.trackArtworkFolderHint,
             keywords: const ['custom cover', 'artwork', 'gif', 'webp'],
           ),
           if (!isDesktopPlatform && mornye != false)
             SettingsSearchEntry(
               icon: Icons.fullscreen,
               title: l10n.motionArtworkFullScreen,
               subtitle: l10n.motionArtworkFullScreenDescription,
               keywords: const [
                 'mornye',
                 'immersive',
                 'animated cover',
                 'status bar',
               ],
             ),
           SettingsSearchEntry(
             icon: Icons.open_in_new,
             title: l10n.libraryExternalPlayer,
             subtitle: l10n.libraryExternalPlayerSubtitle,
             keywords: const ['playback app'],
           ),
           SettingsSearchEntry(
             icon: Icons.play_circle_outline,
             title: l10n.libraryBuiltInPreviewPlayer,
             subtitle: l10n.libraryBuiltInPreviewPlayerSubtitle,
             keywords: const ['internal player'],
           ),
           SettingsSearchEntry(
             icon: Icons.trending_up,
             title: l10n.playbackGainTitle,
             subtitle: l10n.playbackGainDescription,
             keywords: const [
               'gain',
               'volume boost',
               'preamp',
               'amplify',
               'louder',
               'quiet',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.graphic_eq,
             title: l10n.libraryPlaybackNormalization,
             subtitle: l10n.libraryPlaybackNormalizationSubtitle,
             keywords: const [
               'replaygain',
               'volume',
               'loudness',
               'lufs',
               'preamp',
               'album gain',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.hdr_auto_outlined,
             title: l10n.playbackNormalizationAutomatic,
             subtitle: l10n.playbackNormalizationAutomaticDescription,
             keywords: const [
               'replaygain',
               'preamp',
               'automatic',
               'constant volume',
               'clip',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.trending_up,
             title: l10n.playbackNormalizationBoost,
             subtitle: l10n.playbackNormalizationBoostSubtitle,
             keywords: const ['replaygain', 'boost', 'quiet', 'louder', 'clip'],
           ),
           SettingsSearchEntry(
             icon: Icons.volume_up_outlined,
             title: l10n.confirmLoudVolume,
             subtitle: l10n.confirmLoudVolumeDescription,
             keywords: const [
               'volume',
               'limit',
               'limiter',
               'loud',
               'hearing',
               'ears',
               'safe',
               'warning',
             ],
           ),
           if (androidAudio || defaultTargetPlatform == TargetPlatform.iOS)
             SettingsSearchEntry(
               icon: Icons.tune_rounded,
               title: l10n.precisePlayerVolume,
               subtitle: l10n.precisePlayerVolumeHint,
               keywords: const [
                 'volume',
                 'fine',
                 'precise',
                 'steps',
                 '1%',
                 'percent',
               ],
             ),
           if (mornye != true && !isAndroidTv)
             SettingsSearchEntry(
               icon: Icons.palette_outlined,
               title: l10n.playerLookDesign,
               keywords: const [
                 'now playing',
                 'layout',
                 'theme',
                 'customize',
                 'vinyl',
                 'turntable',
                 'record',
                 'cassette',
                 'cd',
                 'sticker',
               ],
             ),
           // A computer's Now Playing keeps one cover and lyrics layout.
           if (!isDesktopPlatform) ...[
             SettingsSearchEntry(
               icon: Icons.fullscreen,
               title: l10n.playerCoverStyle,
               subtitle: l10n.playerCoverStyleFullScreenDescription,
               keywords: const ['artwork', 'cover', 'full screen', 'immersive'],
               targetLabel: classicPlayer ? null : l10n.playerLookDesign,
             ),
             SettingsSearchEntry(
               icon: Icons.blur_linear,
               title: l10n.playerCoverFade,
               subtitle: l10n.playerCoverFadeDescription,
               keywords: const ['artwork', 'cover', 'blur', 'fade', 'gradient'],
               targetLabel: classicPlayer ? null : l10n.playerLookDesign,
             ),
             SettingsSearchEntry(
               icon: Icons.photo_size_select_large_outlined,
               title: l10n.playerCoverSize,
               subtitle: l10n.playerCoverSizeDescription,
               keywords: const ['artwork', 'cover', 'size', 'smaller'],
               targetLabel: classicPlayer ? null : l10n.playerLookDesign,
             ),
             SettingsSearchEntry(
               icon: Icons.fit_screen_outlined,
               title: l10n.playerCoverWhole,
               subtitle: l10n.playerCoverWholeDescription,
               keywords: const [
                 'artwork',
                 'cover',
                 'crop',
                 'cut',
                 'fit',
                 'square',
               ],
               targetLabel: classicPlayer ? null : l10n.playerLookDesign,
             ),
           ],
           SettingsSearchEntry(
             icon: Icons.blur_on,
             title: l10n.playerMovingBackground,
             subtitle: l10n.playerMovingBackgroundDescription,
             keywords: const [
               'animated background',
               'fluid',
               'blur',
               'cover colours',
             ],
           ),
           if (songMixer)
             SettingsSearchEntry(
               icon: Icons.mic,
               title: l10n.songMixerSetting,
               subtitle: l10n.songMixerSettingHint,
               keywords: const [
                 'karaoke',
                 'vocals',
                 'sliders',
                 'horizontal',
                 'vertical',
                 'drums',
                 'bass',
                 'instrumental',
                 'singer',
                 'stems',
                 'lyrics',
                 'sing',
               ],
               targetLabel: l10n.songMixerTitle,
             ),
           if (!isDesktopPlatform) ...[
             SettingsSearchEntry(
               icon: Icons.splitscreen_outlined,
               title: l10n.landscapeLyricsArtwork,
               subtitle: l10n.landscapeLyricsArtworkDescription,
               keywords: const ['landscape', 'lyrics', 'album art', 'details'],
             ),
             SettingsSearchEntry(
               icon: Icons.fullscreen,
               title: l10n.autoHideLyricsControls,
               subtitle: l10n.autoHideLyricsControlsDescription,
               keywords: const [
                 'lyrics',
                 'fullscreen',
                 '5 seconds',
                 'controls',
                 'idle',
               ],
             ),
             SettingsSearchEntry(
               icon: Icons.short_text,
               title: l10n.compactPlayer,
               subtitle: l10n.compactPlayerDescription,
               keywords: const [
                 'lyrics',
                 'compact',
                 'controls',
                 'mini',
                 'larger',
               ],
             ),
           ],
           if (!isDesktopPlatform) ...[
             SettingsSearchEntry(
               icon: Icons.vibration,
               title: l10n.musicHaptics,
               subtitle: l10n.musicHapticsDescription,
               keywords: const ['haptic', 'vibrate', 'vibration', 'beat'],
             ),
             SettingsSearchEntry(
               icon: Icons.volume_off_outlined,
               title: l10n.playbackPauseOnMute,
               subtitle: l10n.playbackPauseOnMuteDescription,
               keywords: const ['mute', 'volume', 'pause', 'resume'],
             ),
             SettingsSearchEntry(
               icon: Icons.headphones_outlined,
               title: l10n.playbackOnHeadphonesConnected,
               subtitle: l10n.playbackHeadphonesChoices,
               keywords: const [
                 'earphone',
                 'headphone',
                 'car',
                 'bluetooth',
                 'connect',
                 'reconnect',
                 'disconnect',
                 'resume',
                 'car',
               ],
             ),
           ] else
             SettingsSearchEntry(
               icon: Icons.bedtime_outlined,
               title: l10n.playbackPauseOnSleep,
               subtitle: l10n.playbackPauseOnSleepDescription,
               keywords: const [
                 'sleep',
                 'hibernate',
                 'suspend',
                 'standby',
                 'lid',
                 'wake',
                 'pause',
               ],
             ),
           SettingsSearchEntry(
             icon: Icons.shuffle,
             title: l10n.playbackShuffleWhenEmpty,
             subtitle: l10n.playbackShuffleWhenEmptyDescription,
             keywords: const [
               'shuffle',
               'random',
               'empty',
               'queue',
               'car',
               'bluetooth',
               'headphone',
             ],
           ),
           if (defaultTargetPlatform == TargetPlatform.android)
             SettingsSearchEntry(
               icon: Icons.stop_circle_outlined,
               title: l10n.playbackStopWhenCleared,
               subtitle: l10n.playbackStopWhenClearedDescription,
               keywords: const [
                 'stop',
                 'close',
                 'swipe',
                 'recents',
                 'background',
                 'kill',
                 'exit',
               ],
             ),
           SettingsSearchEntry(
             icon: Icons.linear_scale,
             title: l10n.gaplessPlayback,
             subtitle: l10n.gaplessPlaybackDescription,
             keywords: const [
               'gapless',
               'gap',
               'silence',
               'transition',
               'album',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.compare_arrows,
             title: 'AutoMix',
             subtitle: l10n.autoMixDescription,
             keywords: const [
               'crossfade',
               'beat matching',
               'duration',
               'pitch',
               'echo',
               'filter',
               'speed',
               'album',
               'straight',
             ],
           ),
           if (androidAudio) ...[
             SettingsSearchEntry(
               icon: Icons.play_circle_outline,
               title: l10n.newPlaybackEngine,
               subtitle: l10n.newPlaybackEngineDescription,
               keywords: [
                 'engine',
                 'beta',
                 'crackle',
                 'static',
                 'distortion',
                 'media player',
                 'audiotrack',
                 if (mornye != true && !isAndroidTv) ...[
                   l10n.outputSampleFormat,
                   l10n.outputBuffer,
                 ],
               ],
             ),
             if (!isAndroidTv)
               SettingsSearchEntry(
                 icon: Icons.fast_forward_outlined,
                 title: l10n.skipSilence,
                 subtitle: l10n.skipSilenceDescription,
                 keywords: const ['silence', 'quiet', 'gap', 'skip'],
               ),
             // Material has one choice of output; what is set by hand for a
             // way stands on the page only while it is the chosen one.
             if (mornye != true && !isAndroidTv) ...[
               SettingsSearchEntry(
                 icon: Icons.usb,
                 title: l10n.outputUsbDac,
                 subtitle: l10n.outputUsbDacHint,
                 keywords: [
                   'usb',
                   'dac',
                   'bit-perfect',
                   'hi-res',
                   l10n.usbBitPerfect,
                   l10n.audioInfoBitDepth,
                   l10n.outputBuffer,
                 ],
               ),
               SettingsSearchEntry(
                 icon: Icons.cable,
                 title: l10n.outputUsbDirect,
                 subtitle: l10n.outputUsbDirectHint,
                 keywords: [
                   'usb',
                   'dac',
                   'driver',
                   'dsd',
                   'dop',
                   'bit-perfect',
                   l10n.usbHardwareVolume,
                   l10n.usbSoftwareVolume,
                   l10n.usbMaxSampleRate,
                   l10n.usbDsdOverPcm,
                   l10n.usbDitherType,
                   l10n.usbFixedVolume,
                   l10n.outputFilter,
                   l10n.outputUsbTransfers,
                   l10n.outputBuffer,
                 ],
               ),
               SettingsSearchEntry(
                 icon: Icons.headphones_outlined,
                 title: l10n.outputHiResPlayer,
                 subtitle: l10n.outputHiResPlayerHint,
                 keywords: [
                   'oboe',
                   'aaudio',
                   'exclusive',
                   'mmap',
                   'hi-res',
                   'dap',
                   l10n.outputSharing,
                   l10n.outputPerformance,
                   l10n.outputSampleFormat,
                   l10n.outputBursts,
                 ],
               ),
             ],
             if (mornye != false || isAndroidTv) ...[
               SettingsSearchEntry(
                 icon: Icons.usb,
                 title: l10n.usbBitPerfect,
                 subtitle: l10n.usbBitPerfectDescription,
                 keywords: [
                   'usb',
                   'dac',
                   'dsd',
                   'dop',
                   'hardware volume',
                   l10n.usbHardwareVolume,
                   l10n.usbSoftwareVolume,
                 ],
               ),
               SettingsSearchEntry(
                 icon: Icons.headphones,
                 title: l10n.dapExclusive,
                 subtitle: l10n.dapExclusiveDescription,
                 keywords: const ['oboe', 'aaudio', 'exclusive', 'hi-res'],
                 targetLabel: l10n.usbBitPerfect,
               ),
             ],
           ],
           // Windows and Linux leave spatial audio to the system; Android TV
           // output is HDMI or a soundbar.
           if ((androidAudio ||
                   spatialAudioPlatform != SpatialAudioPlatform.none) &&
               !isAndroidTv)
             SettingsSearchEntry(
               icon: Icons.spatial_audio_outlined,
               title: l10n.spatialAudio,
               subtitle: l10n.spatialAudioDescription,
               keywords: const [
                 'spatial',
                 'surround',
                 'head tracking',
                 'dolby atmos',
                 '3d',
               ],
             ),
           if (isDesktopPlatform &&
               defaultTargetPlatform == TargetPlatform.windows)
             SettingsSearchEntry(
               icon: Icons.surround_sound_outlined,
               title: l10n.windowsDolbyEngine,
               subtitle: l10n.windowsDolbyEngineDescription,
               keywords: const [
                 'dolby',
                 'atmos',
                 'e-ac-3',
                 'eac3',
                 'ac-4',
                 'ac4',
                 'spatial',
                 'surround',
               ],
             ),
           if (isDesktopPlatform && mornye != true)
             SettingsSearchEntry(
               icon: Icons.lock_outline,
               title: l10n.outputExclusive,
               subtitle: exclusiveOutputLabels(l10n).description,
               keywords: [
                 'wasapi',
                 'hog mode',
                 'alsa',
                 'core audio',
                 'bit-perfect',
                 'mixer',
                 exclusiveOutputLabels(l10n).title,
                 l10n.audioInfoSampleRate,
                 l10n.outputSampleFormat,
                 l10n.outputBuffer,
                 l10n.outputFilterLength,
                 if (defaultTargetPlatform != TargetPlatform.macOS)
                   l10n.outputDeviceBuffer,
                 if (defaultTargetPlatform == TargetPlatform.linux)
                   l10n.audioInfoDevice,
               ],
             ),
           if (isDesktopPlatform && mornye != false)
             SettingsSearchEntry(
               icon: Icons.speaker_outlined,
               title: exclusiveOutputLabels(l10n).title,
               subtitle: exclusiveOutputLabels(l10n).description,
               keywords: const [
                 'exclusive',
                 'wasapi',
                 'hog mode',
                 'alsa',
                 'bit-perfect',
                 'mixer',
               ],
             ),
         ],
       ),
       metadata = [
         SettingsSearchEntry(
           icon: Icons.format_list_bulleted,
           title: l10n.metadataSeparators,
           keywords: const [
             'separator',
             'delimiter',
             'composer',
             'genre',
             'album artist',
           ],
         ),
         SettingsSearchEntry(
           icon: Icons.sell_outlined,
           title: l10n.optionsEmbedMetadata,
           keywords: const ['tags', 'write metadata'],
         ),
         SettingsSearchEntry(
           icon: Icons.sell_outlined,
           title: l10n.downloadMetadataTags,
           keywords: [
             l10n.editMetadataFieldComment,
             l10n.editMetadataFieldGenre,
             l10n.editMetadataFieldLabel,
             l10n.editMetadataFieldComposer,
             l10n.editMetadataFieldCopyright,
             'isrc',
             'upc',
           ],
         ),
         SettingsSearchEntry(
           icon: Icons.people_alt_outlined,
           title: l10n.optionsArtistTagMode,
           keywords: const [
             'artist separator',
             'multiple artists',
             'primary artist',
           ],
         ),
         SettingsSearchEntry(
           icon: Icons.photo_size_select_large_outlined,
           title: l10n.optionsEmbeddedCoverSize,
           subtitle: l10n.optionsEmbeddedCoverSizeDescription,
           keywords: const ['cover size', 'artwork resolution', 'resize image'],
         ),
         SettingsSearchEntry(
           icon: Icons.graphic_eq,
           title: l10n.optionsReplayGain,
           keywords: const ['volume normalization', 'loudness'],
         ),
         SettingsSearchEntry(
           icon: Icons.source_outlined,
           title: l10n.metadataProvidersTitle,
           subtitle: l10n.metadataProvidersSubtitle,
           keywords: const ['metadata priority', 'tag provider'],
         ),
         SettingsSearchEntry(
           icon: Icons.filter_list_outlined,
           title: l10n.downloadDeduplication,
           keywords: const ['duplicate download', 'same song'],
         ),
         SettingsSearchEntry(
           icon: Icons.library_music_outlined,
           title: l10n.downloadQualityVariants,
           subtitle: l10n.downloadQualityVariantsDescription,
           keywords: const ['different quality', 'multiple versions'],
         ),
       ],
       outside = _forPlayer(
         builtInPlayer,
         {l10n.settingsPodcastNotice, l10n.appearancePlayerWidget},
         [
           SettingsSearchEntry(
             icon: Icons.interests_outlined,
             title: l10n.outsideShape,
             keywords: const ['notification', 'widget', 'circle', 'square'],
           ),
           SettingsSearchEntry(
             icon: Icons.palette_outlined,
             title: l10n.outsideCoverColors,
             subtitle: l10n.outsideCoverColorsSubtitle,
             keywords: const ['notification', 'progress', 'color'],
           ),
           SettingsSearchEntry(
             icon: Icons.photo_library_outlined,
             title: l10n.outsidePictures,
             subtitle: l10n.outsidePicturesSubtitle,
             keywords: const ['notification', 'picture', 'artwork'],
           ),
           if (!isDesktopPlatform)
             SettingsSearchEntry(
               icon: Icons.timelapse_outlined,
               title: l10n.outsideCount,
               subtitle: defaultTargetPlatform == TargetPlatform.android
                   ? l10n.outsideCountStatusBar
                   : l10n.outsideCountIsland,
               keywords: const ['live update', 'live activity', 'percent'],
             ),
           SettingsSearchEntry(
             icon: Icons.download_done_outlined,
             title: l10n.outsideNoticeDownloads,
             keywords: const ['notification', 'alert', 'download'],
           ),
           SettingsSearchEntry(
             icon: Icons.library_music_outlined,
             title: l10n.outsideNoticeLibrary,
             keywords: const ['notification', 'alert', 'scan'],
           ),
           SettingsSearchEntry(
             icon: Icons.podcasts,
             title: l10n.settingsPodcastNotice,
             subtitle: l10n.settingsPodcastNoticeSubtitle,
             keywords: const ['podcast', 'notification', 'alert'],
           ),
           if (defaultTargetPlatform != TargetPlatform.iOS)
             SettingsSearchEntry(
               icon: Icons.new_releases_outlined,
               title: l10n.outsideNoticeVersions,
               keywords: const ['notification', 'alert', 'update'],
             ),
           if (!isDesktopPlatform && !isAndroidTv)
             SettingsSearchEntry(
               icon: Icons.style_outlined,
               title: l10n.outsideWidgetDesign,
               keywords: const ['widget', 'home screen', 'theme', 'mornye'],
             ),
           if (defaultTargetPlatform == TargetPlatform.android &&
               !isAndroidTv) ...[
             SettingsSearchEntry(
               icon: Icons.widgets_outlined,
               title: l10n.appearancePlayerWidget,
               subtitle: l10n.appearancePlayerWidgetSubtitle,
               keywords: const ['widget', 'launcher', 'home screen', 'opacity'],
             ),
             SettingsSearchEntry(
               icon: Icons.downloading_outlined,
               title: l10n.outsideDownloadsWidget,
               subtitle: l10n.outsideDownloadsWidgetSubtitle,
               keywords: const ['widget', 'launcher', 'home screen', 'queue'],
             ),
           ],
         ],
       ),
       lockPlayer = [
         if (builtInPlayer && hasLockPlayer) ...[
           SettingsSearchEntry(
             icon: isDesktopPlatform
                 ? Icons.computer
                 : Icons.screen_lock_portrait_outlined,
             title: isDesktopPlatform
                 ? l10n.lockPlayerIdleShow
                 : l10n.lockPlayerShow,
             subtitle: isDesktopPlatform
                 ? l10n.lockPlayerIdleShowSubtitle
                 : l10n.lockPlayerShowSubtitle,
             keywords: const ['lock screen', 'always on', 'screensaver'],
           ),
           SettingsSearchEntry(
             icon: Icons.palette_outlined,
             title: l10n.lockPlayerLook,
             keywords: const ['lock screen', 'theme', 'clock', 'lyrics'],
           ),
           SettingsSearchEntry(
             icon: Icons.style_outlined,
             title: l10n.lockPlayerDesign,
             keywords: const ['lock screen', 'theme', 'material', 'mornye'],
           ),
           if (isDesktopPlatform)
             SettingsSearchEntry(
               icon: Icons.timer_outlined,
               title: l10n.lockPlayerIdleAfter,
               keywords: const ['idle', 'minutes', 'screensaver'],
             ),
           SettingsSearchEntry(
             icon: Icons.motion_photos_on_outlined,
             title: l10n.lockPlayerMovingCovers,
             subtitle: l10n.lockPlayerMovingCoversSubtitle,
             keywords: const ['lock screen', 'animated cover', 'motion'],
           ),
           if (!isDesktopPlatform) ...[
             SettingsSearchEntry(
               icon: Icons.pause_circle_outline,
               title: l10n.lockPlayerWhilePaused,
               keywords: const ['lock screen', 'pause'],
             ),
             SettingsSearchEntry(
               icon: Icons.swap_horiz,
               title: l10n.lockPlayerSwipe,
               keywords: const ['lock screen', 'gesture', 'next'],
             ),
           ],
         ],
       ],
       // The page is listed only with the built-in player.
       spoken = [
         SettingsSearchEntry(
           icon: Icons.radio_outlined,
           title: l10n.settingsRadioTab,
           subtitle: l10n.settingsRadioTabSubtitle,
           keywords: const ['radio', 'podcast', 'audiobook', 'navigation'],
         ),
         SettingsSearchEntry(
           icon: Icons.refresh,
           title: l10n.settingsPodcastAutoRefresh,
           subtitle: l10n.settingsPodcastAutoRefreshSubtitle,
           keywords: const ['podcast', 'refresh', 'feed', 'update'],
         ),
         SettingsSearchEntry(
           icon: Icons.download_outlined,
           title: l10n.settingsPodcastAutoDownload,
           subtitle: l10n.settingsPodcastAutoDownloadSubtitle,
           keywords: const ['podcast', 'offline', 'automatic'],
         ),
         SettingsSearchEntry(
           icon: Icons.delete_sweep_outlined,
           title: l10n.settingsPodcastRemovePlayed,
           subtitle: l10n.settingsPodcastRemovePlayedSubtitle,
           keywords: const ['podcast', 'storage', 'space', 'clean'],
         ),
         if (isDesktopPlatform ||
             defaultTargetPlatform == TargetPlatform.android)
           SettingsSearchEntry(
             icon: Icons.folder_outlined,
             title: l10n.settingsPodcastFolder,
             keywords: const ['podcast', 'folder', 'location', 'files'],
           ),
         SettingsSearchEntry(
           icon: Icons.sd_storage_outlined,
           title: l10n.settingsPodcastDownloads,
           keywords: const ['podcast', 'storage', 'space', 'size'],
         ),
         SettingsSearchEntry(
           icon: Icons.folder_outlined,
           title: l10n.settingsAudiobookFolders,
           subtitle: l10n.settingsAudiobookFoldersSubtitle,
           keywords: const ['audiobook', 'books', 'folder', 'scan'],
         ),
       ],
       lyrics = _forPlayer(
         builtInPlayer,
         {
           l10n.lyricsTextSize,
           l10n.lyricsOffset,
           l10n.wordTimingTitle,
           l10n.lyricsKeepScreenOn,
           l10n.lyricsLockScreen,
           l10n.lyricsLockScreenPreference,
           l10n.lyricsLockScreenKeepTitle,
           l10n.lyricsLockScreenNotification,
           l10n.lyricsLockScreenWidget,
           l10n.lyricsPlayerPreview,
           l10n.lyricsPlayerPreviewTranslation,
           l10n.lyricsRomanize,
           l10n.lyricsRomanizedMainLine,
         },
         [
           SettingsSearchEntry(
             icon: Icons.format_size_rounded,
             title: l10n.lyricsTextSize,
             keywords: const ['font', 'bigger', 'smaller', 'zoom', 'large'],
           ),
           SettingsSearchEntry(
             icon: Icons.timer_outlined,
             title: l10n.lyricsOffset,
             subtitle: l10n.lyricsOffsetSubtitle,
             keywords: [
               l10n.lyricsOffsetOutputs,
               'offset',
               'delay',
               'sync',
               'latency',
               'bluetooth',
               'car',
             ],
           ),
           if (!isAndroidTv)
             SettingsSearchEntry(
               icon: Icons.graphic_eq,
               title: l10n.wordTimingTitle,
               subtitle: l10n.wordTimingSettingsInfo,
               keywords: [
                 l10n.wordTimingAuto,
                 'karaoke',
                 'word sync',
                 'word timing',
               ],
             ),
           SettingsSearchEntry(
             icon: Icons.light_mode_outlined,
             title: l10n.lyricsKeepScreenOn,
             subtitle: l10n.lyricsKeepScreenOnSubtitle,
             keywords: const ['screen timeout', 'awake', 'sleep'],
           ),
           if (!isDesktopPlatform)
             SettingsSearchEntry(
               icon: Icons.screen_lock_portrait_outlined,
               title: l10n.lyricsLockScreen,
               keywords: const ['lockscreen', 'notification', 'media controls'],
             ),
           if (!isDesktopPlatform)
             SettingsSearchEntry(
               icon: Icons.translate_rounded,
               title: l10n.lyricsLockScreenPreference,
               subtitle: l10n.lyricsLockScreenPreferenceDescription,
               keywords: [
                 l10n.lyricsLockScreen,
                 l10n.lyricsOriginal,
                 l10n.lyricsRomanization,
                 l10n.lyricsAiSectionTranslation,
                 'lockscreen',
                 'pronunciation',
                 'transliteration',
               ],
             ),
           if (!isDesktopPlatform)
             SettingsSearchEntry(
               icon: Icons.title_rounded,
               title: l10n.lyricsLockScreenKeepTitle,
               subtitle: l10n.lyricsLockScreenKeepTitleSubtitle,
               keywords: const ['lockscreen', 'lyrics', 'artist', 'track name'],
             ),
           if (defaultTargetPlatform == TargetPlatform.android)
             SettingsSearchEntry(
               icon: Icons.notifications_outlined,
               title: l10n.lyricsLockScreenNotification,
               subtitle: l10n.lyricsLockScreenNotificationSubtitle,
               keywords: const ['lockscreen', 'lyrics', 'media controls'],
             ),
           if (!isDesktopPlatform)
             SettingsSearchEntry(
               icon: Icons.widgets_outlined,
               title: l10n.lyricsLockScreenWidget,
               subtitle: l10n.lyricsLockScreenWidgetSubtitle,
               keywords: const ['lockscreen', 'lyrics', 'home screen'],
             ),
           // The line sits under the phone player's cover only.
           if (!isDesktopPlatform) ...[
             SettingsSearchEntry(
               icon: Icons.lyrics_outlined,
               title: l10n.lyricsPlayerPreview,
               subtitle: l10n.lyricsPlayerPreviewSubtitle,
               keywords: const [
                 'lyric preview',
                 'snippet',
                 'now playing',
                 'karaoke',
               ],
             ),
             SettingsSearchEntry(
               icon: Icons.translate_rounded,
               title: l10n.lyricsPlayerPreviewTranslation,
               subtitle: l10n.lyricsPlayerPreviewTranslationSubtitle,
               keywords: const ['snippet', 'now playing', 'translated'],
             ),
           ],
           SettingsSearchEntry(
             icon: Icons.record_voice_over_outlined,
             title: l10n.lyricsRomanize,
             subtitle: l10n.lyricsRomanizeSubtitle,
             keywords: const [
               'romanization',
               'pronunciation',
               'romaji',
               'pinyin',
               'transliteration',
               'latin',
               'offline',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.swap_vert_rounded,
             title: l10n.lyricsRomanizedMainLine,
             subtitle: l10n.lyricsRomanizedMainLineSubtitle,
             keywords: const ['romanization', 'romaji', 'pinyin', 'main line'],
           ),
           SettingsSearchEntry(
             icon: Icons.auto_awesome_outlined,
             title: l10n.lyricsAiTranslation,
             keywords: const [
               'translate lyrics',
               'api key',
               'openai',
               'gemini',
               'claude',
               'openrouter',
               'aimlapi',
               'ollama',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.subtitles_outlined,
             title: l10n.optionsEmbedLyrics,
             keywords: const ['write lyrics', 'lrc'],
           ),
           SettingsSearchEntry(
             icon: Icons.lyrics_outlined,
             title: l10n.lyricsMode,
             keywords: const ['synced', 'plain', 'lyrics type'],
           ),
           SettingsSearchEntry(
             icon: Icons.source_outlined,
             title: l10n.lyricsProvidersTitle,
             keywords: const ['lyrics priority', 'lyrics source'],
           ),
           SettingsSearchEntry(
             icon: Icons.timer_outlined,
             title: l10n.lyricsPreferBestTiming,
             keywords: const [
               'synced lyrics',
               'word synced',
               'karaoke',
               'plain lyrics',
             ],
           ),
           SettingsSearchEntry(
             icon: Icons.record_voice_over_outlined,
             title: l10n.downloadAppleQqMultiPerson,
             keywords: const ['duet', 'multi singer'],
           ),
           SettingsSearchEntry(
             icon: Icons.graphic_eq_outlined,
             title: l10n.downloadAppleElrcWordSync,
             keywords: const ['word synced', 'elrc'],
           ),
         ],
       ),
       download = [
         SettingsSearchEntry(
           icon: Icons.extension_outlined,
           title: l10n.sectionService,
           keywords: const ['download provider', 'default service'],
         ),
         SettingsSearchEntry(
           icon: Icons.tune,
           title: l10n.downloadAskBeforeDownload,
           subtitle: l10n.downloadAskQualitySubtitle,
           keywords: const ['quality picker', 'ask quality'],
         ),
         SettingsSearchEntry(
           icon: Icons.verified_outlined,
           title: l10n.downloadRedownloadFakeHiRes,
           subtitle: l10n.downloadRedownloadFakeHiResSubtitle,
           keywords: const ['hi-res', 'hires', 'fake', 'upsampled', '24-bit'],
         ),
         SettingsSearchEntry(
           icon: Icons.auto_fix_high_outlined,
           title: l10n.downloadAutoConvert,
           subtitle: l10n.downloadAutoConvertSubtitle,
           keywords: const [
             'automatic conversion',
             'mp3',
             'm4a',
             'aac',
             'opus',
             'alac',
             'apple lossless',
             'bitrate',
           ],
         ),
         SettingsSearchEntry(
           icon: Icons.audio_file_outlined,
           title: l10n.downloadAutoConvertFormat,
           subtitle: l10n.downloadAutoConvertOutputSubtitle,
           keywords: const ['convert to', 'flac', 'mp3', 'opus'],
         ),
         SettingsSearchEntry(
           icon: Icons.high_quality_outlined,
           title: l10n.downloadAutoConvertMaxBitDepth,
           keywords: const ['16-bit', '24-bit', 'flac limit'],
         ),
         SettingsSearchEntry(
           icon: Icons.graphic_eq,
           title: l10n.downloadAutoConvertMaxSampleRate,
           keywords: const ['44.1 khz', '48 khz', 'resample'],
         ),
         SettingsSearchEntry(
           icon: Icons.auto_fix_high_outlined,
           title: l10n.downloadAutoConvertSmartDither,
           subtitle: l10n.trackConvertDitherSmartDescription,
           keywords: const ['dither', 'tpdf', 'noise shaping'],
         ),
         SettingsSearchEntry(
           icon: Icons.waves_outlined,
           title: l10n.trackConvertDitherSmartType,
           keywords: const ['tpdf hp', 'high-pass dither'],
         ),
         SettingsSearchEntry(
           icon: Icons.speed_outlined,
           title: l10n.downloadAutoConvertBitrate,
           subtitle: l10n.downloadAutoConvertBitrateSubtitle,
           keywords: const ['bitrate', 'kbps', 'lossy quality'],
         ),
         SettingsSearchEntry(
           icon: Icons.wifi,
           title: l10n.settingsDownloadNetwork,
           subtitle: l10n.settingsDownloadNetworkSubtitle,
           keywords: const ['wifi only', 'mobile data'],
         ),
         SettingsSearchEntry(
           icon: Icons.dynamic_feed_outlined,
           title: l10n.settingsConcurrentDownloads,
           subtitle: l10n.settingsConcurrentDownloadsSubtitle,
           keywords: const ['parallel downloads', 'simultaneous'],
         ),
         if (defaultTargetPlatform == TargetPlatform.android)
           SettingsSearchEntry(
             icon: Icons.downloading_outlined,
             title: l10n.downloadNativeWorker,
             subtitle: l10n.downloadNativeWorkerSubtitle,
             keywords: const ['background worker', 'android worker'],
           ),
         SettingsSearchEntry(
           icon: Icons.security_outlined,
           title: l10n.downloadNetworkCompatibilityMode,
           keywords: const ['network fallback', 'connection compatibility'],
         ),
         SettingsSearchEntry(
           icon: Icons.lan_outlined,
           title: l10n.downloadAllowLocalNetwork,
           keywords: const ['lan', 'private network'],
         ),
         SettingsSearchEntry(
           icon: Icons.manage_search,
           title: l10n.optionsPrimaryProvider,
           subtitle: l10n.optionsPrimaryProviderSubtitle,
           keywords: const ['search source', 'metadata source'],
         ),
         SettingsSearchEntry(
           icon: Icons.tab_outlined,
           title: l10n.optionsDefaultSearchTab,
           subtitle: l10n.optionsDefaultSearchTabSubtitle,
           keywords: const ['track album artist playlist'],
         ),
         SettingsSearchEntry(
           icon: Icons.sync,
           title: l10n.optionsAutoFallback,
           subtitle: l10n.optionsAutoFallbackSubtitle,
           keywords: const ['automatic provider fallback'],
         ),
         SettingsSearchEntry(
           icon: Icons.extension_outlined,
           title: l10n.downloadFallbackExtensions,
           subtitle: l10n.downloadFallbackExtensionsSubtitle,
           keywords: const ['provider order'],
         ),
         SettingsSearchEntry(
           icon: Icons.public,
           title: l10n.downloadSongLinkRegion,
           keywords: const ['country', 'region'],
         ),
         SettingsSearchEntry(
           icon: Icons.file_download_outlined,
           title: l10n.settingsAutoExportFailed,
           subtitle: l10n.settingsAutoExportFailedSubtitle,
           keywords: const ['failed downloads', 'export errors'],
         ),
       ],
       files = [
         SettingsSearchEntry(
           icon: Icons.folder_outlined,
           title: l10n.downloadDirectory,
           keywords: const ['download folder', 'saf', 'storage path'],
         ),
         SettingsSearchEntry(
           icon: Icons.dns_outlined,
           title: l10n.networkDownloadDestination,
           keywords: const ['nas', 'smb', 'network share', 'server folder'],
         ),
         SettingsSearchEntry(
           icon: Icons.text_fields,
           title: l10n.downloadFilenameFormat,
           keywords: const ['file naming', 'template'],
         ),
         SettingsSearchEntry(
           icon: Icons.music_note_outlined,
           title: l10n.downloadSingleFilenameFormat,
           keywords: const ['single naming', 'file template'],
         ),
         SettingsSearchEntry(
           icon: Icons.image_outlined,
           title: l10n.downloadSaveFolderCover,
           subtitle: l10n.downloadSaveFolderCoverSubtitle,
           keywords: const ['folder.jpg', 'cover file', 'album art', 'artwork'],
         ),
         SettingsSearchEntry(
           icon: Icons.photo_size_select_large_outlined,
           title: l10n.downloadFolderCoverSize,
           subtitle: l10n.downloadFolderCoverSizeDescription,
           keywords: const ['cover resolution', 'folder.jpg size', 'resize'],
           // Shown only while covers are saved, so land on that switch.
           targetLabel: l10n.downloadSaveFolderCover,
         ),
         SettingsSearchEntry(
           icon: Icons.motion_photos_on_outlined,
           title: l10n.downloadSaveMotionArtwork,
           subtitle: l10n.downloadSaveMotionArtworkSubtitle,
           keywords: const ['cover.mp4', 'motion cover', 'video', 'animation'],
         ),
         SettingsSearchEntry(
           icon: Icons.library_music_outlined,
           title: l10n.downloadSeparateSinglesFolder,
           keywords: const ['singles directory'],
         ),
         SettingsSearchEntry(
           icon: Icons.folder_outlined,
           title: l10n.downloadAlbumFolderStructure,
           keywords: const ['album directory', 'folder template'],
         ),
         SettingsSearchEntry(
           icon: Icons.create_new_folder_outlined,
           title: l10n.downloadFolderOrganization,
           keywords: const ['organize folders', 'directory layout'],
         ),
         SettingsSearchEntry(
           icon: Icons.folder_copy_outlined,
           title: l10n.downloadFolderTemplate,
           keywords: const [
             'folder placeholders',
             'custom path',
             'release date',
             'subfolders',
             'upc',
           ],
         ),
         SettingsSearchEntry(
           icon: Icons.playlist_play_outlined,
           title: l10n.downloadCreatePlaylistSourceFolder,
           keywords: const ['playlist directory'],
         ),
         SettingsSearchEntry(
           icon: Icons.person_search_outlined,
           title: l10n.downloadUseAlbumArtistForFolders,
           keywords: const ['album artist directory'],
         ),
         SettingsSearchEntry(
           icon: Icons.filter_alt_outlined,
           title: l10n.downloadArtistNameFilters,
           keywords: const ['artist folder filter'],
         ),
         SettingsSearchEntry(
           icon: Icons.person_outline,
           title: l10n.downloadUsePrimaryArtistOnly,
           keywords: const ['main artist folder'],
         ),
         SettingsSearchEntry(
           icon: Icons.group_remove_outlined,
           title: l10n.downloadFilterContributing,
           keywords: const ['featured artist folder'],
         ),
         SettingsSearchEntry(
           icon: Icons.drive_file_move_outlined,
           title: l10n.reorganizeLibraryTitle,
           subtitle: l10n.reorganizeLibrarySubtitle,
           keywords: const [
             'reorganize library',
             'move files',
             'rename files',
             'existing downloads',
           ],
         ),
         SettingsSearchEntry(
           icon: Icons.folder_delete_outlined,
           title: l10n.removeEmptyFoldersTitle,
           subtitle: l10n.removeEmptyFoldersSubtitle,
           keywords: const [
             'empty folders',
             'delete folder',
             'artist folder',
             'album folder',
             'clean up',
           ],
         ),
         if (defaultTargetPlatform == TargetPlatform.android)
           SettingsSearchEntry(
             icon: Icons.folder_special_outlined,
             title: l10n.allFilesAccess,
             subtitle: l10n.allFilesAccessDescription,
             keywords: const ['storage permission', 'manage files'],
           ),
       ],
       app = [
         SettingsSearchEntry(
           icon: Icons.tab_outlined,
           title: l10n.optionsStartupTab,
           subtitle: l10n.optionsStartupTabSubtitle,
           keywords: [
             'default tab',
             l10n.navHome,
             l10n.mornyeSearch,
             l10n.navLibrary,
             if (showsRadioTab) l10n.navRadio,
           ],
         ),
         if (builtInPlayer &&
             mornye != true &&
             !isAndroidTv &&
             !isDesktopPlatform)
           SettingsSearchEntry(
             icon: Icons.settings_outlined,
             title: l10n.optionsSettingsTab,
             subtitle: l10n.optionsSettingsTabSubtitle,
             keywords: const ['bottom bar', 'navbar', 'tab bar', 'buttons'],
           ),
         SettingsSearchEntry(
           icon: Icons.extension,
           title: l10n.optionsExtensionStore,
           subtitle: l10n.optionsExtensionStoreSubtitle,
           keywords: const ['repository', 'plugin store'],
         ),
         SettingsSearchEntry(
           icon: Icons.update,
           title: l10n.optionsAutoUpdateExtensions,
           subtitle: l10n.optionsAutoUpdateExtensionsSubtitle,
           keywords: const ['extension updates', 'auto update', 'repository'],
         ),
         SettingsSearchEntry(
           icon: Icons.open_in_browser,
           title: l10n.extensionVerificationBrowserTitle,
           keywords: const ['captcha', 'turnstile', 'external browser'],
         ),
         SettingsSearchEntry(
           icon: Icons.system_update,
           title: l10n.optionsCheckUpdates,
           subtitle: l10n.optionsCheckUpdatesSubtitle,
           keywords: const ['app update'],
         ),
         SettingsSearchEntry(
           icon: Icons.new_releases,
           title: l10n.optionsUpdateChannel,
           keywords: const ['stable', 'preview', 'beta'],
         ),
         SettingsSearchEntry(
           icon: Icons.cleaning_services_outlined,
           title: l10n.cleanupOrphanedDownloads,
           subtitle: l10n.cleanupOrphanedDownloadsSubtitle,
           keywords: const ['stale queue', 'missing download'],
         ),
         SettingsSearchEntry(
           icon: Icons.delete_forever,
           title: l10n.optionsClearHistory,
           subtitle: l10n.optionsClearHistorySubtitle,
           keywords: const ['delete history'],
         ),
         SettingsSearchEntry(
           icon: Icons.history_toggle_off_outlined,
           title: l10n.settingsSaveDownloadHistory,
           subtitle: l10n.settingsSaveDownloadHistorySubtitle,
           keywords: const ['remember downloads'],
         ),
         SettingsSearchEntry(
           icon: Icons.bug_report,
           title: l10n.optionsDetailedLogging,
           keywords: const ['debug logs', 'diagnostics'],
         ),
       ],
       cache = [
         SettingsSearchEntry(
           icon: Icons.folder_outlined,
           title: l10n.cacheAppDirectory,
           subtitle: l10n.cacheAppDirectoryDesc,
           keywords: const ['application cache'],
         ),
         SettingsSearchEntry(
           icon: Icons.timer_outlined,
           title: l10n.cacheTempDirectory,
           subtitle: l10n.cacheTempDirectoryDesc,
           keywords: const ['temporary files'],
         ),
         SettingsSearchEntry(
           icon: Icons.image_outlined,
           title: l10n.cacheCoverImage,
           subtitle: l10n.cacheCoverImageDesc,
           keywords: const ['artwork cache'],
         ),
         SettingsSearchEntry(
           icon: Icons.library_music_outlined,
           title: l10n.cacheLibraryCover,
           subtitle: l10n.cacheLibraryCoverDesc,
           keywords: const ['local artwork cache'],
         ),
         SettingsSearchEntry(
           icon: Icons.graphic_eq_outlined,
           title: l10n.cacheAudioAnalysis,
           subtitle: l10n.cacheAudioAnalysisDesc,
           keywords: const ['spectrogram cache'],
         ),
         SettingsSearchEntry(
           icon: Icons.video_library_outlined,
           title: l10n.cacheMotionArtwork,
           subtitle: l10n.cacheMotionArtworkDesc,
           keywords: const ['animated covers', 'offline video covers'],
         ),
         SettingsSearchEntry(
           icon: Icons.explore_outlined,
           title: l10n.cacheExploreFeed,
           subtitle: l10n.cacheExploreFeedDesc,
           keywords: const ['home feed cache'],
         ),
         SettingsSearchEntry(
           icon: Icons.memory_outlined,
           title: l10n.cacheTrackLookup,
           subtitle: l10n.cacheTrackLookupDesc,
           keywords: const ['search cache'],
         ),
         SettingsSearchEntry(
           icon: Icons.image_search_outlined,
           title: l10n.cacheRepairArtwork,
           subtitle: l10n.cacheRepairArtworkDesc,
           keywords: const ['artwork', 'album cover', 'csv', 'playlist'],
         ),
         SettingsSearchEntry(
           icon: Icons.cleaning_services_outlined,
           title: l10n.cacheCleanupUnused,
           subtitle: l10n.cacheCleanupUnusedDesc,
           keywords: const ['clear cache', 'free space'],
         ),
         SettingsSearchEntry(
           icon: Icons.delete_sweep_outlined,
           title: l10n.cacheClearAll,
           keywords: const ['delete all cache'],
         ),
       ],
       backup = [
         SettingsSearchEntry(
           icon: Icons.vpn_key_outlined,
           title: l10n.backupIncludeSecrets,
           subtitle: l10n.backupIncludeSecretsDescription,
           keywords: const ['tokens', 'credentials'],
         ),
         SettingsSearchEntry(
           icon: Icons.ios_share,
           title: l10n.backupExportButton,
           subtitle: l10n.backupExportSectionDescription,
           keywords: const [
             'create backup',
             'save settings',
             'listening history',
             'recommendations',
           ],
         ),
         SettingsSearchEntry(
           icon: Icons.settings_backup_restore,
           title: l10n.backupImportButton,
           subtitle: l10n.backupImportSectionDescription,
           keywords: const ['restore backup', 'load settings'],
         ),
         SettingsSearchEntry(
           icon: Icons.schedule,
           title: l10n.backupAuto,
           subtitle: l10n.backupAutoDescription,
           keywords: const ['automatic backup', 'auto backup', 'reinstall'],
         ),
       ],
       logs = [
         SettingsSearchEntry(
           icon: Icons.filter_list,
           title: l10n.logFilterLevel,
           subtitle: l10n.logFilterBySeverity,
           targetLabel: l10n.logFilterSection,
           keywords: const ['severity', 'error warning debug'],
         ),
         SettingsSearchEntry(
           icon: Icons.search,
           title: l10n.logSearchHint,
           targetLabel: l10n.logFilterSection,
           keywords: const ['find logs'],
         ),
         SettingsSearchEntry(
           icon: Icons.copy,
           title: l10n.logCopyLogs,
           targetLabel: l10n.logFilterSection,
           keywords: const ['clipboard'],
         ),
         SettingsSearchEntry(
           icon: Icons.share,
           title: l10n.logShareLogs,
           targetLabel: l10n.logFilterSection,
           keywords: const ['export logs'],
         ),
         SettingsSearchEntry(
           icon: Icons.delete_outline,
           title: l10n.logClearLogs,
           targetLabel: l10n.logFilterSection,
           keywords: const ['delete logs'],
         ),
       ],
       about = [
         SettingsSearchEntry(
           icon: Icons.info_outline,
           title: l10n.aboutVersion,
           keywords: const ['build number', 'app version'],
         ),
         SettingsSearchEntry(
           icon: Icons.people_outline,
           title: l10n.aboutContributors,
           keywords: const ['developers', 'credits'],
         ),
         SettingsSearchEntry(
           icon: Icons.translate,
           title: l10n.aboutTranslators,
           keywords: const ['translation credits'],
         ),
         SettingsSearchEntry(
           icon: Icons.code,
           title: l10n.aboutMobileSource,
           keywords: const ['github', 'source code'],
         ),
         SettingsSearchEntry(
           icon: Icons.bug_report_outlined,
           title: l10n.aboutReportIssue,
           subtitle: l10n.aboutReportIssueSubtitle,
           keywords: const ['bug report'],
         ),
         SettingsSearchEntry(
           icon: Icons.lightbulb_outline,
           title: l10n.aboutFeatureRequest,
           subtitle: l10n.aboutFeatureRequestSubtitle,
           keywords: const ['suggestion', 'idea'],
         ),
         SettingsSearchEntry(
           icon: Icons.telegram,
           title: l10n.aboutTelegramChannel,
           subtitle: l10n.aboutTelegramChannelSubtitle,
           keywords: const ['social'],
         ),
         SettingsSearchEntry(
           icon: Icons.forum_outlined,
           title: l10n.aboutTelegramChat,
           subtitle: l10n.aboutTelegramChatSubtitle,
           keywords: const ['community', 'support chat'],
         ),
       ];

  /// [entries], without those titled in [playerOnly] when another app plays.
  static List<SettingsSearchEntry> _forPlayer(
    bool builtInPlayer,
    Set<String> playerOnly,
    List<SettingsSearchEntry> entries,
  ) => builtInPlayer
      ? entries
      : [
          for (final entry in entries)
            if (!playerOnly.contains(entry.title)) entry,
        ];

  /// The Playback page's [entries]; when another app plays, only the
  /// [choice] between the players is left on that page.
  static List<SettingsSearchEntry> _playerChoiceOnly(
    bool builtInPlayer,
    Set<String> choice,
    List<SettingsSearchEntry> entries,
  ) => builtInPlayer
      ? entries
      : [
          for (final entry in entries)
            if (choice.contains(entry.title)) entry,
        ];

  final List<SettingsSearchEntry> extensions;
  final List<SettingsSearchEntry> appearance;
  final List<SettingsSearchEntry> library;
  final List<SettingsSearchEntry> playback;
  final List<SettingsSearchEntry> metadata;
  final List<SettingsSearchEntry> lyrics;

  /// The notifications and widgets.
  final List<SettingsSearchEntry> outside;

  /// The player over the lock screen, or a computer's idle page.
  final List<SettingsSearchEntry> lockPlayer;

  /// The Podcasts and audiobooks page.
  final List<SettingsSearchEntry> spoken;
  final List<SettingsSearchEntry> download;
  final List<SettingsSearchEntry> files;
  final List<SettingsSearchEntry> app;
  final List<SettingsSearchEntry> cache;
  final List<SettingsSearchEntry> backup;
  final List<SettingsSearchEntry> logs;
  final List<SettingsSearchEntry> about;
}
