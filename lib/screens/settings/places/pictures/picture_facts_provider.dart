import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/output_tuning.dart';
import 'package:mornye/models/playback_output.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/lock_player_wiring.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/network_offline_provider.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/providers/usb_output_provider.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/services/folder_path_template.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_source_names.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/look_textures.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/scrobbling/scrobbler.dart';
import 'package:mornye/services/spatial_audio.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_provider_names.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:mornye/widgets/settings_previews_files.dart';

/// The newest songs, one of an album, read again when the Library changes.
final pictureSongsProvider = FutureProvider.autoDispose<List<PictureSong>>((
  ref,
) async {
  final includeLocal = ref.watch(
    settingsProvider.select((s) => s.localLibraryEnabled),
  );
  ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
  if (includeLocal) ref.watch(localLibraryIndexRevisionProvider);
  final rows = await LibraryDatabase.instance.getQueueTrackPage(
    QueueLibraryDbQuery(includeLocal: includeLocal, limit: 80),
  );
  final songs = <PictureSong>[];
  final albums = <(String, String)>{};
  for (final row in rows) {
    final item = UnifiedLibraryItem.fromQueueRow(row);
    if (item == null || !albums.add((item.albumName, item.artistName))) {
      continue;
    }
    songs.add(
      PictureSong(
        title: item.trackName,
        artist: item.artistName,
        album: item.albumName,
      ),
    );
    if (songs.length == 16) break;
  }
  return songs;
});

/// Where a song goes and what it is called there, by the app's own rules.
final pictureFilesProvider = FutureProvider.autoDispose<PictureFiles>((
  ref,
) async {
  // Only what names a file; the rules read the settings as a whole.
  ref.watch(
    settingsProvider.select(
      (s) => Object.hash(
        s.filenameFormat,
        s.folderOrganization,
        s.folderPathTemplate,
        s.separateSingles,
        s.albumFolderStructure,
        s.createPlaylistFolder,
        s.useAlbumArtistForFolders,
        s.usePrimaryArtistOnly,
        s.filterContributingArtistsInAlbumArtist,
        s.saveFolderCover,
        s.downloadDirectory,
      ),
    ),
  );
  final format = ref.watch(settingsProvider.select(_downloadFormat));
  final settings = ref.read(settingsProvider);
  final year = '${DateTime.now().year}';
  final track = Track(
    id: 'example',
    name: PictureFiles.title,
    artistName: PictureFiles.artist,
    albumArtist: PictureFiles.artist,
    albumName: PictureFiles.album,
    duration: 200,
    trackNumber: 3,
    discNumber: 1,
    releaseDate: '$year-01-01',
    albumType: 'album',
    totalTracks: 10,
  );
  final tags = <String, dynamic>{
    'title': track.name,
    'artist': track.artistName,
    'album': track.albumName,
    'track': track.trackNumber,
    'disc': track.discNumber,
    'year': year,
    'date': track.releaseDate,
    'isrc': 'EXABC2600001',
    'upc': '012345678905',
    'provider': 'example',
    'provider_id': '123',
    'playlist_position': 5,
    'playlistPosition': 5,
    'quality': 'LOSSLESS',
    'quality_variant': '',
  };

  String name;
  try {
    name = await PlatformBridge.sanitizeFilename(
      await PlatformBridge.buildFilename(settings.filenameFormat, tags),
    );
  } catch (_) {
    // Without the formatter the format itself is the honest answer.
    name = settings.filenameFormat;
  }

  final custom =
      !settings.separateSingles && settings.folderOrganization == 'custom';
  List<String> folders;
  if (custom) {
    String path;
    try {
      path = await FolderPathTemplate.expand(settings.folderPathTemplate, {
        ...tags,
        'artist': filesPreviewFolderArtist(track, settings),
        'album_artist': track.artistName,
        'playlist': PictureFiles.playlist,
      });
    } catch (_) {
      path = settings.folderPathTemplate;
    }
    folders = [
      if (settings.createPlaylistFolder) PictureFiles.playlist,
      ...path.split('/').where((part) => part.isNotEmpty),
    ];
  } else {
    folders = filesPreviewFolders(
      track,
      settings,
      playlistName: PictureFiles.playlist,
    );
  }
  final root = settings.downloadDirectory
      .split(RegExp(r'[/\\:]'))
      .where((part) => part.trim().isNotEmpty);
  return PictureFiles(
    folders: [root.isEmpty ? 'Mornye' : root.last, ...folders],
    name: '$name.${format.extension}',
    folderCover:
        settings.saveFolderCover &&
        folders.isNotEmpty &&
        folders.last.toLowerCase().contains(PictureFiles.album),
  );
});

/// The servers saved in the app; the person's own linked devices are not
/// among them.
final _serversProvider = FutureProvider.autoDispose<int>((ref) async {
  // Read again after the pages that add and remove servers.
  ref.watch(networkUploadConnectionsProvider);
  final linked = ref.watch(linkSourceNamesProvider);
  final storage = ref.watch(networkOfflineStorageProvider);
  final connections = await storage.connections();
  return connections.where((server) => !linked.containsKey(server.id)).length;
});

final _accountsProvider = Provider.autoDispose<PictureAccounts>((ref) {
  final runtime = ref.watch(musicPlayerRuntimeProvider);
  final services = <Scrobbler>[
    runtime.lastfm,
    runtime.librefm,
    runtime.listenBrainz,
  ];
  void changed() => ref.invalidateSelf();
  for (final service in services) {
    service.addListener(changed);
    unawaited(service.initialize());
  }
  ref.onDispose(() {
    for (final service in services) {
      service.removeListener(changed);
    }
  });
  final on = [
    for (final service in services) service.connected && service.enabled,
  ];
  return (
    lastfm: on[0],
    librefm: on[1],
    listenBrainz: on[2],
    discord: ref.watch(
      settingsProvider.select((s) => s.discordRichPresenceEnabled),
    ),
  );
});

typedef _Devices = ({int count, bool connected, bool isPhone});

final _devicesProvider = Provider.autoDispose<_Devices>((ref) {
  if (isDesktopPlatform) {
    return ref.watch(
      linkDesktopHostProvider.select((state) {
        final devices = state.devices.where((device) => !device.subsonicOnly);
        final connected = state.clients.isNotEmpty;
        final platform = connected
            ? state.clients.first.platform
            : devices.firstOrNull?.platform;
        return (
          count: math.max(devices.length, state.clients.length),
          connected: connected,
          isPhone:
              platform == null || platform == 'android' || platform == 'ios',
        );
      }),
    );
  }
  if (!ref.watch(linkClientSupportedProvider)) {
    return (count: 0, connected: false, isPhone: false);
  }
  return ref.watch(
    linkClientControllerProvider.select((state) {
      final connected = state.servers
          .where(
            (server) =>
                state.connections[server.serverId] ==
                LinkConnectionState.connected,
          )
          .firstOrNull;
      return (
        count: state.servers.length,
        connected: connected != null,
        isPhone: (connected ?? state.servers.firstOrNull)?.isPhone ?? false,
      );
    }),
  );
});

typedef _Download = ({
  PictureQuality quality,
  String format,
  String extension,
  int megabytes,
});

// Of a song of four minutes.
int _megabytesAt(int kbps) => math.max(1, (kbps * 240 / 8000).round());

/// What a download ends up as: the quality asked for, then the conversion.
_Download _downloadFormat(AppSettings settings) {
  final asked = settings.audioQuality.toLowerCase().replaceAll('_', '');
  final kbps = RegExp(
    r'(?<!\d)(64|96|128|160|192|256|320)(?!\d)',
  ).firstMatch(asked)?.group(1);
  final lossy =
      kbps != null ||
      asked == 'high' ||
      asked == 'low' ||
      const ['mp3', 'aac', 'opus', 'lossy'].any(asked.contains);
  final deep =
      !lossy &&
      (asked.contains('hires') ||
          asked.contains('master') ||
          asked.contains('24'));

  _Download small(String format, String extension, int rate) => (
    quality: PictureQuality.small,
    format: format,
    extension: extension,
    megabytes: _megabytesAt(rate),
  );
  _Download full(String format, String extension, {required bool deep}) => (
    quality: deep ? PictureQuality.hiRes : PictureQuality.cd,
    format: '$format ${deep ? 24 : 16}-bit',
    extension: extension,
    megabytes: deep ? 78 : 34,
  );

  if (settings.autoConvertDownloads) {
    final format = normalizeAutoConvertFormat(settings.autoConvertFormat);
    if (!isLosslessAutoConvertFormat(format)) {
      return small(
        format == 'opus' ? 'Opus' : format.toUpperCase(),
        format == 'aac' ? 'm4a' : format,
        autoConvertBitrateKbps(settings.autoConvertBitrate),
      );
    }
    if (!lossy) {
      return full(
        format.toUpperCase(),
        format == 'alac' ? 'm4a' : format,
        deep: deep && settings.autoConvertMaxBitDepth != 16,
      );
    }
  }
  if (lossy) {
    final rate = int.tryParse(kbps ?? '') ?? 320;
    if (asked.contains('opus')) return small('Opus', 'opus', rate);
    if (asked.contains('aac')) return small('AAC', 'm4a', rate);
    return small('MP3', 'mp3', rate);
  }
  return full('FLAC', 'flac', deep: deep);
}

/// The gain of the equalizer and the headphones' correction together, at
/// frequencies as far apart as they are heard.
List<double> _equalizerCurve(EqualizerState state) {
  final playing = state.playing;
  if (!playing.enabled && playing.correction.isEmpty) return const [];
  const count = PictureFacts.equalizerPoints;
  return [
    for (var i = 0; i < count; i++)
      _roundedGain(playing, 40 * math.pow(400, i / (count - 1)).toDouble()),
  ];
}

double _roundedGain(EqualizerSettings playing, double hz) {
  final gain =
      (playing.enabled ? playing.responseAt(hz) : 0) + playing.correctionAt(hz);
  return (gain * 10).roundToDouble() / 10;
}

List<PictureSource> _lyricsSources(
  List<String> ids,
  List<Extension> extensions,
) {
  final names = {
    for (final extension in extensions)
      if (extension.enabled && extension.hasLyricsProvider)
        'extension:${extension.id.toLowerCase()}': extension.displayName,
  };
  return [
    for (final id in ids)
      if (names[id] case final name?)
        PictureSource(id, name)
      else if (!id.startsWith('extension:'))
        PictureSource(id, lyricsProviderDisplayName(id, names)),
  ];
}

List<PictureSource> _downloadSources(
  ExtensionState state,
  AppSettings settings,
) {
  final chosen = resolveEffectiveDownloadService(
    settings.defaultService,
    state,
  );
  final allowed = settings.downloadFallbackExtensionIds;
  final providers = state.downloadProviders();
  return [
    for (final extension in providers)
      if (extension.id == chosen)
        PictureSource(extension.id, extension.displayName),
    for (final extension in providers)
      if (extension.id != chosen &&
          (allowed == null || allowed.contains(extension.id)))
        PictureSource(extension.id, extension.displayName),
  ];
}

/// Counts the pictures and textures that have come in: the ones the player and
/// the lock screen in use show are read here.
final _playerArtProvider = NotifierProvider.autoDispose<_PlayerArt, int>(
  _PlayerArt.new,
);

class _PlayerArt extends Notifier<int> {
  @override
  int build() {
    final look = ref.watch(playerLooksProvider.select((looks) => looks.look));
    final pictures = {
      if (!look.isClassic) ...look.pictures,
      ...?ref.watch(ownLockLookProvider)?.pictures,
    };
    final art = Listenable.merge([
      ...pictures.map(LookPictures.instance.changesFor),
      LookTextures.ready,
    ]);
    void came() => state++;
    art.addListener(came);
    ref.onDispose(() => art.removeListener(came));
    for (final id in pictures) {
      unawaited(LookPictures.instance.load(id));
    }
    return 0;
  }
}

/// How the app is set now. The words come from the page, which knows the
/// language.
final pictureFactsProvider = Provider.autoDispose<PictureFacts>((ref) {
  final settings = ref.watch(settingsProvider);
  final theme = ref.watch(themeProvider);
  final extensions = ref.watch(extensionProvider);
  final backup = ref.watch(
    autoBackupStatusProvider.select(
      (status) => (
        last: status.lastSuccess,
        failed: status.error != null,
        running: status.running,
      ),
    ),
  );
  final count = ref.watch(
    libraryCountsProvider(
      LibraryCountsRequest.all(
        localLibraryEnabled: settings.localLibraryEnabled,
      ),
    ).select((counts) => counts.value?.allTrackCount),
  );
  final devices = ref.watch(_devicesProvider);
  final download = _downloadFormat(settings);
  final desktop = isDesktopPlatform;
  final android = !desktop && defaultTargetPlatform == TargetPlatform.android;
  final output = desktop
      ? PlaybackOutput.onComputer(settings)
      : android
      ? PlaybackOutput.onAndroid(settings)
      : PlaybackOutput.automatic;
  final dac = android ? ref.watch(usbOutputProvider) : null;
  final usb = android ? ref.watch(usbStatusProvider) : const UsbAudioStatus();
  // A computer's exclusive output plays songs one by one.
  final mixes = settings.autoMix && !(desktop && settings.exclusiveOutput);
  final look = ref.watch(playerLooksProvider.select((looks) => looks.look));

  return PictureFacts(
    songs: ref.watch(pictureSongsProvider).value ?? const [],
    songCount: count,
    scanning: ref.watch(localLibraryProvider.select((s) => s.isScanning)),
    themeMode: theme.themeMode,
    seed: theme.seedColor,
    palette: theme.accentPalette,
    wallpaper: theme.useDynamicColor
        ? ref.watch(initialDynamicColorsProvider)?.schemes
        : null,
    pureBlack: theme.useAmoled,
    softLight: theme.softLightBackground,
    libraryGrid: settings.historyViewMode == 'grid',
    interfaceScale: settings.interfaceScale,
    hideStatusBar: settings.hideStatusBar,
    animationSpeed: settings.animationSpeed,
    snow: ref.watch(holidayDecorationProvider),
    fullScreenCover:
        settings.playerCoverStyleFor(mornye: false) == 'fullscreen',
    coverSize: settings.playerCoverSize,
    coverFade: 1 - playerCoverFadeStart(.5, settings.playerCoverFade),
    coverWhole: settings.playerCoverWhole,
    movingBackground: settings.playerMovingBackground,
    player: look.isClassic ? null : look,
    playerArt: ref.watch(_playerArtProvider),
    playerStaysOpen: settings.desktopPlayerExpanded,
    equalizer: _equalizerCurve(ref.watch(equalizerProvider)),
    speed: settings.playbackSpeed,
    pitch: settings.playbackPitch,
    sameLoudness:
        settings.playbackNormalization &&
        !(android && ref.watch(songsUnchangedProvider)),
    spatial:
        settings.spatialAudio &&
        spatialAudioPlatform != SpatialAudioPlatform.none,
    gapless: settings.gaplessPlayback,
    mix: mixes ? .3 + .7 * _blendLength(settings.autoMixDuration) : 0,
    autoplay: settings.autoplay,
    skipBack: settings.skipBackSeconds,
    skipForward: settings.skipForwardSeconds,
    headphonesResume: !desktop && settings.headphoneResume != 'off',
    haptics: !desktop && settings.musicHaptics,
    hasDirectOutput: desktop || android,
    output: output,
    usbDac: android && (dac?.connected ?? output.isUsb),
    outputRefused: desktop
        ? ref.watch(exclusiveOutputStatusProvider) ==
              ExclusiveOutputStatus.unavailable
        : usb.isRefused ||
              output == PlaybackOutput.hiResPlayer &&
                  settings.outputTuning.aaudioSharing == AAudioSharing.shared,
    songRate: usb.reason == 'active' ? usb.sampleRate : null,
    sentRate: usb.reason == 'active' ? usb.outputSampleRate : null,
    dacLevel: _level(android ? ref.watch(usbVolumeProvider) : null),
    lyricsScale: theme.lyricsTextScale,
    lyricsOffset: theme.lyricsOffsetMs / 1000,
    lyricLine: settings.playerShowLyricSnippet,
    lockScreenLyrics: !desktop && settings.lockScreenLyrics,
    romanize: settings.lyricsRomanize,
    romanizedFirst: settings.lyricsRomanizedMainLine,
    translate: settings.lyricsAutoTranslate,
    translateTo: lyricsTranslationTargetFor(
      settings,
    ).code.split('-').first.toLowerCase(),
    lyricsSources: _lyricsSources(
      settings.lyricsProviders,
      extensions.extensions,
    ),
    servers: ref.watch(_serversProvider).value ?? 0,
    devices: devices.count,
    deviceConnected: devices.connected,
    deviceIsPhone: devices.isPhone,
    hasSpoken:
        ref.watch(
          podcastsProvider.select(
            (state) => state.shows.any((show) => show.show.isFollowed),
          ),
        ) ||
        ref.watch(audiobooksProvider.select((state) => state.books.isNotEmpty)),
    looksForEpisodes: settings.podcastAutoRefresh,
    downloadsEpisodes: settings.podcastAutoDownload,
    newEpisodes: ref.watch(
      podcastsProvider.select(
        (state) => state.shows
            .where((show) => show.show.isFollowed)
            .fold(0, (sum, show) => sum + show.newEpisodes),
      ),
    ),
    quality: download.quality,
    format: download.format,
    songMegabytes: download.megabytes,
    downloadsAtOnce: settings.concurrentDownloads,
    extensions: _downloadSources(extensions, settings),
    fallback: settings.autoFallback,
    files: ref.watch(pictureFilesProvider).value ?? const PictureFiles(),
    writesTags: settings.embedMetadata,
    tagCoverSize: settings.embeddedCoverMaxDimension,
    skippedTags: settings.excludedDownloadTags,
    startTab: settings.effectiveStartupTab,
    radioTab: settings.showsRadioTab,
    extensionTab: settings.showExtensionStore,
    outside: settings.outsideLook,
    lockPlayer: settings.lockPlayer,
    lockPlayerIsMornye: ref.watch(lockPlayerIsMornyeProvider),
    lockLook: ref.watch(ownLockLookProvider),
    backupOn: settings.autoBackupEnabled,
    backupRunning: backup.running,
    backupFailed: backup.failed,
    lastBackup: backup.last,
    accounts: ref.watch(_accountsProvider),
    version: AppInfo.version,
  );
});

/// How far up the [volume] of a DAC is; about the middle without one.
double _level(UsbVolumeState? volume) =>
    volume == null || !volume.available || volume.maxDb <= volume.minDb
    ? .47
    : ((volume.currentDb - volume.minDb) / (volume.maxDb - volume.minDb)).clamp(
        0,
        1,
      );

/// The length of a blend of [seconds], 0 to 1; 0 seconds (automatic) draws
/// a typical one.
double _blendLength(int seconds) =>
    seconds <= 0 ? .27 : math.sqrt(((seconds - 3) / 57).clamp(0, 1));
