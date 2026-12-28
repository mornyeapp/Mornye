import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/lock_player_look.dart' show hasLockPlayer;
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/network_storage_screen.dart';
import 'package:mornye/screens/settings/about_page.dart';
import 'package:mornye/screens/settings/app_settings_page.dart';
import 'package:mornye/screens/settings/appearance_settings_page.dart';
import 'package:mornye/screens/settings/backup_restore_page.dart';
import 'package:mornye/screens/settings/cache_management_page.dart';
import 'package:mornye/screens/settings/download_settings_page.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/screens/settings/files_settings_page.dart';
import 'package:mornye/screens/settings/keyboard_shortcuts_page.dart';
import 'package:mornye/screens/settings/library_settings_page.dart';
import 'package:mornye/screens/settings/link_desktop_settings_page.dart';
import 'package:mornye/screens/settings/link_settings_page.dart';
import 'package:mornye/screens/settings/lock_player_settings_page.dart';
import 'package:mornye/screens/settings/lyrics_settings_page.dart';
import 'package:mornye/screens/settings/metadata_settings_page.dart';
import 'package:mornye/screens/settings/outside_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/screens/settings/podcasts_settings_page.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Whether another device is paired or this device is shared.
final settingsLinkInUseProvider = Provider.autoDispose<bool>((ref) {
  final phone = ref.watch(linkClientSupportedProvider);
  if (!phone && !isDesktopPlatform) return false;
  if (ref.watch(linkDesktopHostProvider.select((host) => host.enabled))) {
    return true;
  }
  return phone &&
      ref.watch(
        linkClientControllerProvider.select((s) => s.servers.isNotEmpty),
      );
});

/// The parts [place] has on this device. An external player takes the parts
/// that only shape the app's own player with it.
List<SettingsPart> settingsPlaceParts(
  WidgetRef ref,
  SettingsPlace place, {
  bool watch = false,
}) {
  final player = settingsProvider.select((s) => s.usesBuiltInPlayer);
  final builtInPlayer = watch ? ref.watch(player) : ref.read(player);
  // Android can share downloads with TVs even with an external player.
  bool linked() =>
      Platform.isAndroid ||
      builtInPlayer ||
      (watch
          ? ref.watch(settingsLinkInUseProvider)
          : ref.read(settingsLinkInUseProvider));
  return [
    for (final part in place.parts)
      if (switch (part) {
        SettingsPart.output => builtInPlayer && playbackHasOutput,
        SettingsPart.devices => linked(),
        SettingsPart.lock => builtInPlayer && hasLockPlayer,
        SettingsPart.player ||
        SettingsPart.sound ||
        SettingsPart.upNext ||
        SettingsPart.reading ||
        SettingsPart.spoken ||
        SettingsPart.accounts => builtInPlayer,
        _ => true,
      })
        part,
  ];
}

/// The places that have something to set on this device, in their order.
List<SettingsPlace> settingsPlaces(WidgetRef ref, {bool watch = false}) => [
  for (final place in SettingsPlace.values)
    if (settingsPlaceParts(ref, place, watch: watch).isNotEmpty) place,
];

/// The options of [part] as a sliver, for a list inside a place.
Widget settingsPartSliver(SettingsPart part) => switch (part) {
  SettingsPart.theme => const AppearanceSettingsPage(),
  SettingsPart.layout => const AppearanceSettingsPage(
    section: AppearanceSettingsSection.layout,
  ),
  SettingsPart.text => const AppearanceSettingsPage(
    section: AppearanceSettingsSection.textAndMotion,
  ),
  SettingsPart.player => const PlaybackSettingsPage(
    section: PlaybackSettingsSection.playerScreen,
  ),
  SettingsPart.lock => const LockPlayerSettingsPage(),
  SettingsPart.sound => const PlaybackSettingsPage(
    section: PlaybackSettingsSection.sound,
  ),
  SettingsPart.upNext => const PlaybackSettingsPage(
    section: PlaybackSettingsSection.upNext,
  ),
  SettingsPart.controls => const PlaybackSettingsPage(
    section: PlaybackSettingsSection.controls,
  ),
  SettingsPart.output => const PlaybackSettingsPage(
    section: PlaybackSettingsSection.output,
  ),
  SettingsPart.reading => const LyricsSettingsPage(
    section: LyricsSettingsSection.reading,
  ),
  SettingsPart.language => const LyricsSettingsPage(
    section: LyricsSettingsSection.language,
  ),
  SettingsPart.sources => const LyricsSettingsPage(
    section: LyricsSettingsSection.sources,
  ),
  SettingsPart.folders => const LibrarySettingsPage(),
  SettingsPart.network => const NetworkStorageScreen(),
  SettingsPart.devices =>
    isDesktopPlatform
        ? const LinkDesktopSettingsPage()
        : const LinkSettingsPage(),
  SettingsPart.spoken => const PodcastsSettingsPage(),
  SettingsPart.quality => const DownloadSettingsPage(),
  SettingsPart.extensions => const ExtensionsPage(),
  SettingsPart.files => const FilesSettingsPage(),
  SettingsPart.tags => const MetadataSettingsPage(),
  SettingsPart.storage => const CacheManagementPage(),
  SettingsPart.general =>
    isDesktopPlatform
        ? const SliverMainAxisGroup(
            slivers: [AppSettingsPage(), _ShortcutsRow()],
          )
        : const AppSettingsPage(),
  SettingsPart.outside => const OutsideSettingsPage(),
  SettingsPart.backup => const BackupRestorePage(),
  SettingsPart.accounts => const PlaybackSettingsPage(
    section: PlaybackSettingsSection.accounts,
  ),
  SettingsPart.about => const AboutPage(),
};

/// The options of [part] as a page of its own, as the style without places
/// shows them.
Widget settingsPartPage(SettingsPart part) => switch (part) {
  SettingsPart.general => const AppSettingsPage(),
  _ => settingsPartSliver(part),
};

/// The keys of a computer, a list of their own behind one row.
class _ShortcutsRow extends StatelessWidget {
  const _ShortcutsRow();

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(top: 16),
      child: SettingsGroup(
        connected: true,
        children: [
          SettingsItem(
            icon: Icons.keyboard_outlined,
            title: context.l10n.settingsKeyboardShortcuts,
            subtitle: context.l10n.settingsKeyboardShortcutsSubtitle,
            onTap: () => unawaited(
              pushPage<void>(context, (_) => const KeyboardShortcutsPage()),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The rows of [catalog] by the part that has them.
Map<SettingsPart, List<SettingsSearchEntry>> settingsPartEntries(
  AppLocalizations l10n,
  SettingsSearchCatalog catalog,
) {
  final parts = <SettingsPart, List<SettingsSearchEntry>>{};
  void add(SettingsPart part, SettingsSearchEntry entry) =>
      (parts[part] ??= []).add(entry);
  void all(SettingsPart part, List<SettingsSearchEntry> entries) {
    for (final entry in entries) {
      add(part, entry);
    }
  }

  for (final entry in catalog.appearance) {
    add(switch (appearanceSectionFor(l10n, entry.targetLabel)) {
      null => SettingsPart.theme,
      AppearanceSettingsSection.layout => SettingsPart.layout,
      AppearanceSettingsSection.textAndMotion => SettingsPart.text,
    }, entry);
  }
  for (final entry in catalog.playback) {
    add(switch (playbackSectionFor(l10n, entry.targetLabel)) {
      PlaybackSettingsSection.sound => SettingsPart.sound,
      PlaybackSettingsSection.upNext => SettingsPart.upNext,
      PlaybackSettingsSection.controls => SettingsPart.controls,
      PlaybackSettingsSection.output => SettingsPart.output,
      PlaybackSettingsSection.playerScreen => SettingsPart.player,
      PlaybackSettingsSection.accounts => SettingsPart.accounts,
    }, entry);
  }
  for (final entry in catalog.lyrics) {
    add(switch (lyricsSectionFor(l10n, entry.targetLabel)) {
      LyricsSettingsSection.reading => SettingsPart.reading,
      LyricsSettingsSection.language => SettingsPart.language,
      LyricsSettingsSection.sources => SettingsPart.sources,
    }, entry);
  }
  all(SettingsPart.folders, catalog.library);
  all(SettingsPart.spoken, catalog.spoken);
  all(SettingsPart.quality, catalog.download);
  all(SettingsPart.extensions, catalog.extensions);
  all(SettingsPart.files, catalog.files);
  all(SettingsPart.tags, catalog.metadata);
  all(SettingsPart.storage, catalog.cache);
  all(SettingsPart.general, catalog.app);
  all(SettingsPart.lock, catalog.lockPlayer);
  all(SettingsPart.outside, catalog.outside);
  all(SettingsPart.backup, catalog.backup);
  all(SettingsPart.about, catalog.about);
  // The log is a page behind one row of About.
  for (final entry in catalog.logs) {
    add(
      SettingsPart.about,
      SettingsSearchEntry(
        icon: entry.icon,
        title: entry.title,
        subtitle: entry.subtitle,
        keywords: entry.keywords,
        targetLabel: l10n.logTitle,
      ),
    );
  }
  return parts;
}

/// What a part is called besides its name, for a search.
List<String> settingsPartKeywords(SettingsPart part) => switch (part) {
  SettingsPart.theme => const ['dark', 'light', 'amoled', 'color'],
  SettingsPart.layout => const ['grid', 'home'],
  SettingsPart.text => const ['font', 'animation'],
  SettingsPart.player => const ['now playing', 'cover'],
  SettingsPart.lock => const ['lock screen', 'always on', 'screensaver'],
  SettingsPart.sound => const ['audio', 'playback'],
  SettingsPart.upNext => const ['queue', 'gapless'],
  SettingsPart.controls => const ['skip', 'headphones'],
  SettingsPart.output => const ['usb', 'dac', 'exclusive'],
  SettingsPart.reading => const ['lrc', 'synced'],
  SettingsPart.language => const ['translation', 'romanization'],
  SettingsPart.sources => const ['provider'],
  SettingsPart.folders => const ['scan', 'local', 'duplicate'],
  SettingsPart.network => const [
    'nas',
    'server',
    'smb',
    'webdav',
    'http',
    'subsonic',
  ],
  SettingsPart.devices => const [
    'computer',
    'desktop',
    'pc',
    'mac',
    'phone',
    'pair',
    'link',
    'remote',
    'dlna',
    'tv',
  ],
  SettingsPart.spoken => const ['podcast', 'audiobook', 'episode'],
  SettingsPart.quality => const [
    'flac',
    'concurrent',
    'network',
    'wifi',
    'service',
    'region',
  ],
  SettingsPart.extensions => const ['plugin', 'provider', 'priority', 'store'],
  SettingsPart.files => const ['saf', 'folder', 'filename', 'path'],
  SettingsPart.tags => const ['metadata', 'cover', 'artwork', 'isrc'],
  SettingsPart.storage => const ['cache', 'clear', 'space', 'temp'],
  SettingsPart.general => const ['update', 'channel', 'language'],
  SettingsPart.outside => const ['notification', 'widget', 'alert', 'badge'],
  SettingsPart.backup => const ['export', 'import', 'restore', 'json'],
  SettingsPart.accounts => const ['scrobble', 'last.fm', 'discord'],
  SettingsPart.about => const [
    'version',
    'license',
    'contributor',
    'support',
    'log',
  ],
};
