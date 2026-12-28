import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart' show BuildContext, ThemeMode;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/playback_output.dart';
import 'package:mornye/models/settings.dart' show StartupTab;
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/services/cache_overview.dart';
import 'package:mornye/services/lyrics_translation_languages.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/string_utils.dart' show formatBytes;
import 'package:mornye/widgets/player_look/look_names.dart';

/// How the app is set now, with the room it takes once that is measured.
final placedFactsProvider = Provider.autoDispose<PictureFacts>((ref) {
  final facts = ref.watch(pictureFactsProvider);
  final sizes = ref.watch(cacheOverviewProvider);
  return sizes == null
      ? facts
      : facts.copyWith(
          storage: PictureStorage(
            temporary:
                sizes.appCacheStats.totalSizeBytes +
                (sizes.tempStats?.totalSizeBytes ?? 0) +
                sizes.exploreCacheBytes,
            covers:
                sizes.coverStats.totalSizeBytes +
                sizes.libraryCoverStats.totalSizeBytes,
            movingCovers: sizes.motionStats.totalSizeBytes,
            analysis: sizes.audioAnalysisStats.totalSizeBytes,
          ),
        );
});

/// The one line under the name of each place: how it is set now.
Map<SettingsPlace, String> watchPlaceFacts(
  BuildContext context,
  WidgetRef ref,
) {
  final l10n = context.l10n;
  final facts = ref.watch(placedFactsProvider);
  final builtInPlayer = ref.watch(
    settingsProvider.select((s) => s.usesBuiltInPlayer),
  );
  final extensions = ref.watch(
    extensionProvider.select((s) => s.extensions.length),
  );
  final animatedCovers = ref.watch(
    settingsProvider.select((s) => s.motionArtworkEnabled),
  );
  return {
    for (final place in SettingsPlace.values)
      place: _factOf(
        l10n,
        facts,
        place,
        builtInPlayer: builtInPlayer,
        extensions: extensions,
        animatedCovers: animatedCovers,
      ),
  };
}

String _factOf(
  AppLocalizations l10n,
  PictureFacts facts,
  SettingsPlace place, {
  required bool builtInPlayer,
  required int extensions,
  required bool animatedCovers,
}) => switch (place) {
  SettingsPlace.appearance => [
    switch (facts.themeMode) {
      ThemeMode.system => l10n.settingsFactThemeSystem,
      ThemeMode.light => l10n.appearanceThemeLight,
      ThemeMode.dark => l10n.appearanceThemeDark,
    },
    if (facts.wallpaper != null) l10n.settingsFactWallpaper,
  ].join(', '),
  SettingsPlace.layout => [
    facts.libraryGrid
        ? l10n.appearanceHistoryViewGrid
        : l10n.appearanceHistoryViewList,
    if (facts.interfaceScale != 1) '${(facts.interfaceScale * 100).round()}%',
  ].join(', '),
  SettingsPlace.player =>
    facts.player != null
        ? l10n.lookName(facts.player!)
        : facts.movingBackground
        ? l10n.playerMovingBackground
        // A computer's player has one look, so what moves in it says more.
        : isDesktopPlatform
        ? (animatedCovers ? l10n.motionArtwork : l10n.playerCoverStyleDefault)
        : facts.fullScreenCover
        ? l10n.playerCoverStyleFullScreen
        : l10n.playerCoverStyleCard,
  SettingsPlace.playback =>
    !builtInPlayer
        ? l10n.libraryExternalPlayer
        : [
            if (facts.mix > 0)
              l10n.queueAutoMix
            else if (facts.gapless)
              l10n.settingsFactGapless
            else
              l10n.settingsFactPause,
            if (facts.autoplay) l10n.queueAutoplay,
          ].join(', '),
  SettingsPlace.sound => _listed([
    ?switch (facts.output) {
      PlaybackOutput.automatic => null,
      PlaybackOutput.usbDac => l10n.outputUsbDac,
      PlaybackOutput.usbDirect => l10n.outputUsbDirect,
      PlaybackOutput.hiResPlayer => l10n.outputHiResPlayer,
      PlaybackOutput.exclusive => l10n.outputExclusive,
    },
    if (facts.equalizer.isNotEmpty) l10n.equalizerTitle,
    if (facts.speed != 1) '${_number(facts.speed)}x',
    if (facts.sameLoudness) l10n.libraryPlaybackNormalization,
  ], l10n.networkStreamOriginal),
  SettingsPlace.lyrics =>
    facts.translate
        ? l10n.settingsFactTranslated(
            lyricsTranslationLanguageFor(facts.translateTo)?.nativeName ??
                facts.translateTo,
          )
        : facts.romanize
        ? l10n.settingsFactRomanized
        : l10n.settingsFactAsSung,
  SettingsPlace.library => switch (facts.songCount) {
    null || 0 => l10n.settingsFactNoSongs,
    final count => l10n.homeFirstSongs(count),
  },
  SettingsPlace.devices =>
    isDesktopPlatform && facts.devices == 0
        ? l10n.linkDesktopNoDevices
        : facts.deviceConnected
        ? l10n.linkStateConnected
        : l10n.linkStateDisconnected,
  SettingsPlace.spoken =>
    facts.hasSpoken
        ? l10n.podcastNewEpisodesCount(facts.newEpisodes)
        : l10n.podcastEmptyTitle,
  SettingsPlace.downloads => facts.format,
  SettingsPlace.files =>
    facts.files.name
        .replaceAll(PictureFiles.title, l10n.folderExampleTrack)
        .replaceAll(PictureFiles.artist, l10n.folderExampleArtistName)
        .replaceAll(PictureFiles.album, l10n.folderExampleAlbumName),
  SettingsPlace.extensions => l10n.backupContentsExtensions(extensions),
  SettingsPlace.general =>
    '${l10n.optionsStartupTab}: ${switch (facts.startTab) {
      StartupTab.home => l10n.navHome,
      StartupTab.search => l10n.mornyeSearch,
      StartupTab.library => l10n.navLibrary,
      StartupTab.radio => l10n.navRadio,
    }}',
  // Measured once the page has settled.
  SettingsPlace.storage => switch (facts.storage) {
    null => '',
    final storage => l10n.settingsPodcastDownloadsSize(
      formatBytes(storage.clearable.fold(0, (sum, bytes) => sum + bytes)),
    ),
  },
  SettingsPlace.backup => switch (facts.lastBackup) {
    _ when facts.backupRunning => l10n.backupAutoRunning,
    null => l10n.settingsPictureNoBackup,
    final time => DateFormat.yMMMd(l10n.localeName).format(time.toLocal()),
  },
  SettingsPlace.accounts => _listed([
    if (facts.accounts.lastfm) 'Last.fm',
    if (facts.accounts.librefm) 'Libre.fm',
    if (facts.accounts.listenBrainz) 'ListenBrainz',
    if (facts.accounts.discord) 'Discord',
  ], l10n.linkStateDisconnected),
  SettingsPlace.about => l10n.extensionsVersion(facts.version),
};

/// The first two of [on], or [otherwise] while nothing is.
String _listed(List<String> on, String otherwise) =>
    on.isEmpty ? otherwise : on.take(2).join(', ');

String _number(double value) => value
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');
