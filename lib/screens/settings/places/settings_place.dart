import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// The places of Settings, a tile each. Every option lives in one part of one
/// place; only what needs a whole page, such as the equalizer, opens one.
enum SettingsPlace {
  appearance(Icons.palette_outlined, [
    SettingsPart.theme,
    SettingsPart.text,
  ], leads: true),
  layout(Icons.grid_view_outlined, [SettingsPart.layout]),
  player(Icons.smart_display_outlined, [
    SettingsPart.player,
    SettingsPart.lock,
  ]),
  playback(Icons.play_circle_outline, [
    SettingsPart.upNext,
    SettingsPart.controls,
  ], leads: true),
  sound(Icons.graphic_eq, [SettingsPart.sound, SettingsPart.output]),
  lyrics(Icons.lyrics_outlined, [
    SettingsPart.reading,
    SettingsPart.language,
    SettingsPart.sources,
  ]),
  library(Icons.library_music_outlined, [
    SettingsPart.folders,
    SettingsPart.network,
  ], leads: true),
  devices(Icons.devices_outlined, [SettingsPart.devices]),
  spoken(Icons.podcasts, [SettingsPart.spoken]),
  downloads(Icons.download_outlined, [SettingsPart.quality], leads: true),
  files(Icons.folder_outlined, [SettingsPart.files, SettingsPart.tags]),
  extensions(Icons.extension_outlined, [SettingsPart.extensions]),
  general(Icons.settings_outlined, [
    SettingsPart.general,
    SettingsPart.outside,
  ], leads: true),
  storage(Icons.storage_outlined, [SettingsPart.storage]),
  backup(Icons.settings_backup_restore, [SettingsPart.backup]),
  accounts(Icons.person_outline, [SettingsPart.accounts]),
  about(Icons.info_outline, [SettingsPart.about]);

  const SettingsPlace(this.icon, this.parts, {this.leads = false});

  final IconData icon;
  final List<SettingsPart> parts;

  /// Whether its tile is a wide one that opens a group of tiles.
  final bool leads;

  String title(AppLocalizations l10n) => switch (this) {
    appearance => l10n.settingsAppearance,
    playback => l10n.libraryPlayback,
    lyrics => l10n.settingsLyrics,
    library => l10n.navLibrary,
    downloads => l10n.settingsGroupDownloads,
    _ => parts.first.title(l10n),
  };
}

/// A part of a [SettingsPlace], with a picture of its own.
enum SettingsPart {
  theme,
  layout,
  text,
  player,
  lock,
  sound,
  upNext,
  controls,
  output,
  reading,
  language,
  sources,
  folders,
  network,
  devices,
  spoken,
  quality,
  extensions,
  files,
  tags,
  storage,
  general,
  outside,
  backup,
  accounts,
  about;

  SettingsPlace get place =>
      SettingsPlace.values.firstWhere((place) => place.parts.contains(this));

  String title(AppLocalizations l10n) => switch (this) {
    theme => l10n.sectionTheme,
    layout => l10n.sectionLayout,
    text => l10n.appearancePartTextMotion,
    player => l10n.sectionPlayer,
    lock => isDesktopPlatform ? l10n.lockPlayerIdleTitle : l10n.lockPlayerTitle,
    sound => l10n.playbackSound,
    upNext => l10n.nowPlayingUpNext,
    controls => l10n.playbackControlsComputer,
    output => l10n.audioInfoOutput,
    reading => l10n.settingsPartReading,
    language => l10n.sectionLanguage,
    sources => l10n.onboardingExtensionSources,
    folders => l10n.libraryFolders,
    network => l10n.downloadPartNetwork,
    devices => l10n.linkDevicesTitle,
    spoken => l10n.settingsPartSpoken,
    quality => l10n.audioInfoQuality,
    extensions => l10n.settingsExtensions,
    files => l10n.settingsPartFiles,
    tags => l10n.settingsPartTags,
    storage => l10n.settingsPartStorage,
    general => l10n.settingsPartGeneral,
    outside => l10n.outsideTitle,
    backup => l10n.settingsPartBackup,
    accounts => l10n.settingsPartAccounts,
    about => l10n.settingsAbout,
  };
}
