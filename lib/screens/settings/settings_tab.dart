import 'dart:async';
import 'dart:io';
import 'dart:math' show max, min;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/profile_overview_provider.dart'
    show ProfileTraitFact, profileTraitsProvider;
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/screens/settings/profile_settings_page.dart';
import 'package:mornye/screens/settings/profile_share_screen.dart'
    show profileTraitLine;
import 'package:mornye/screens/settings/about_page.dart';
import 'package:mornye/screens/settings/app_settings_page.dart';
import 'package:mornye/screens/settings/appearance_settings_page.dart';
import 'package:mornye/screens/settings/backup_restore_page.dart';
import 'package:mornye/screens/settings/cache_management_page.dart';
import 'package:mornye/screens/settings/donate_page.dart';
import 'package:mornye/screens/settings/download_settings_page.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/screens/settings/files_settings_page.dart';
import 'package:mornye/screens/settings/keyboard_shortcuts_page.dart';
import 'package:mornye/screens/settings/library_settings_page.dart';
import 'package:mornye/screens/settings/link_desktop_settings_page.dart';
import 'package:mornye/screens/settings/link_settings_page.dart';
import 'package:mornye/screens/network_storage_screen.dart';
import 'package:mornye/screens/settings/log_screen.dart';
import 'package:mornye/screens/settings/lyrics_settings_page.dart';
import 'package:mornye/screens/settings/podcasts_settings_page.dart';
import 'package:mornye/screens/settings/metadata_settings_page.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressGive;
import 'package:mornye/widgets/mornye_page_sheet.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/track_card.dart';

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

/// Names a Settings page, so the open one stays open when the list changes.
enum _Page {
  donate,
  appearance,
  playback,
  lyrics,
  spoken,
  library,
  networkStorage,
  link,
  linkDesktop,
  download,
  extensions,
  files,
  metadata,
  app,
  keyboard,
  cache,
  backup,
  logs,
  about,
}

class _Destination {
  _Destination({
    required this.id,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.pageBuilder,
    this.hint,
    this.keywords = const [],
    this.searchEntries,
    this.beta = false,
  });

  final _Page id;
  final IconData icon;
  final MaterialColor iconColor;
  final String title;
  final String subtitle;
  final Widget Function() pageBuilder;

  /// The plain line a Material phone shows under the title, when it says
  /// more than [subtitle] does.
  final String? hint;

  /// Marks the entry with a Beta tag in the phone list. The desktop category
  /// column is too narrow for it, so those pages show the tag themselves.
  final bool beta;

  /// Extra search terms for things the title does not spell out (e.g. "SAF"
  /// for the Files page), so a user can find a page by what it does.
  final List<String> keywords;
  final List<SettingsSearchEntry> Function()? searchEntries;

  late final _searchText = SettingsSearchQuery.normalize([
    title,
    subtitle,
    ...keywords,
  ]);

  bool matches(SettingsSearchQuery query) => query.matches(_searchText);
}

class _SearchResult {
  const _SearchResult(this.destination, [this.entry]);

  final _Destination destination;
  final SettingsSearchEntry? entry;

  static List<_SearchResult> find(
    Iterable<_Destination> destinations,
    SettingsSearchQuery query,
  ) => [
    for (final destination in destinations) ...[
      if (destination.matches(query)) _SearchResult(destination),
      if (destination.searchEntries case final entries?)
        for (final entry in entries())
          if (entry.matches(query)) _SearchResult(destination, entry),
    ],
  ];
}

/// Destinations that stay visually connected inside one settings card.
class _Group {
  const _Group({required this.destinations, this.title});

  final List<_Destination> destinations;

  /// The heading a Material phone shows over the card.
  final String? title;
}

/// Opens Settings as a page sheet, as Mornye phones and tablets show it.
Future<void> showSettingsSheet(
  BuildContext context, {
  AppRemoteConfigService? remoteConfigService,
  ValueChanged<Animation<double>>? onSlide,
}) => showMornyePageSheet<void>(
  context: context,
  onSlide: onSlide,
  builder: (_) => Scaffold(
    body: SettingsTab(asPage: true, remoteConfigService: remoteConfigService),
  ),
);

class SettingsTab extends ConsumerStatefulWidget {
  const SettingsTab({super.key, this.asPage = false, this.remoteConfigService});

  final bool asPage;
  final AppRemoteConfigService? remoteConfigService;

  @override
  ConsumerState<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends ConsumerState<SettingsTab> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  AppLocalizations? _cachedLocalizations;
  bool? _cachedBuiltInPlayer;
  bool? _cachedShowsRadioTab;
  bool? _cachedLinkListed;
  bool? _cachedMornye;
  bool? _cachedHolidaySeason;
  List<_Group>? _cachedGroups;
  final _query = ValueNotifier('');
  late final AppRemoteConfigService _remoteConfigService =
      widget.remoteConfigService ?? AppRemoteConfigService();

  /// Desktop list-detail: the selected category ([_profileSelection] for the
  /// profile), the setting a search result points at, and the detail pane's
  /// navigator. Each selection gets a fresh navigator, so the pages pushed
  /// for the previous category close. Opens on the first page: Appearance,
  /// or Download with an external player.
  int _selected = 0;
  String? _selectedTarget;
  var _detailNavigatorKey = GlobalKey<NavigatorState>();
  static const int _profileSelection = -1;

  /// The open category after it left the list (Link turned off while another
  /// app plays): its page stays open and no category is marked.
  static const int _unlistedSelection = -2;
  _Destination? _unlisted;

  /// Whether the detail pane fades in: after a category change, not when
  /// Settings first opens.
  bool _fadeDetail = false;

  /// A computer, and a Material tablet, show the categories beside the open
  /// page once the window has room for both.
  bool _supportsListDetail(BuildContext context) =>
      !widget.asPage && (isDesktopPlatform || materialWideLayout(context));

  /// The narrowest Settings area that holds both panes: a computer from
  /// [listDetailMinWidth], a touch screen from Material's expanded width.
  double _listDetailWidth() =>
      isDesktopPlatform ? listDetailMinWidth : listDetailMinTouchWidth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_supportsListDetail(context)) {
      ShellNavigationService.registerSettingsDetailNavigator(
        owner: this,
        navigator: _backNavigator,
      );
    }
  }

  /// The pages Back closes: the detail pane's, or with one pane the
  /// shell's Settings navigator, which also covers a pane opened before.
  NavigatorState? _backNavigator() {
    if (!mounted) return null;
    final tab = Navigator.maybeOf(context);
    final detail = _detailNavigatorKey.currentState;
    if (detail == null || (tab?.canPop() ?? false)) return tab;
    return detail;
  }

  @override
  void dispose() {
    ShellNavigationService.unregisterSettingsDetailNavigator(this);
    _searchController.dispose();
    _searchFocusNode.dispose();
    _query.dispose();
    super.dispose();
  }

  /// Related destinations share one card. A Material phone names each group
  /// over its card; elsewhere whitespace alone separates them.
  List<_Group> _groups(BuildContext context) {
    final l10n = context.l10n;
    final settings = ref.read(settingsProvider);
    final builtInPlayer = settings.usesBuiltInPlayer;
    // Android can share downloads with TVs even with an external player.
    final linkListed =
        Platform.isAndroid ||
        builtInPlayer ||
        ref.read(settingsLinkInUseProvider);
    // Search leaves out the rows only the other style shows.
    final mornye = context.isMornye;
    final holidaySeason = ref.read(holidaySeasonProvider);
    if (identical(_cachedLocalizations, l10n) &&
        _cachedBuiltInPlayer == builtInPlayer &&
        _cachedShowsRadioTab == settings.showsRadioTab &&
        _cachedLinkListed == linkListed &&
        _cachedMornye == mornye &&
        _cachedHolidaySeason == holidaySeason &&
        _cachedGroups != null) {
      return _cachedGroups!;
    }

    // Opening Settings needs only the categories. Build the localized index
    // on the first search and keep it for the lifetime of these groups.
    late final searchCatalog = SettingsSearchCatalog(
      l10n,
      androidAudio: Platform.isAndroid,
      builtInPlayer: builtInPlayer,
      showsRadioTab: settings.showsRadioTab,
      holidaySeason: holidaySeason,
      mornye: mornye,
    );
    final donate = _Destination(
      id: _Page.donate,
      icon: Icons.favorite_outline,
      iconColor: Colors.pink,
      title: l10n.settingsDonate,
      subtitle: l10n.settingsDonateSubtitle,
      keywords: const ['support', 'ko-fi', 'sponsor'],
      pageBuilder: () => DonatePage(remoteConfigService: _remoteConfigService),
    );
    final appearance = _Destination(
      id: _Page.appearance,
      icon: Icons.palette_outlined,
      iconColor: Colors.purple,
      title: l10n.settingsAppearance,
      subtitle: l10n.settingsAppearanceSubtitle,
      hint: l10n.settingsAppearanceHint,
      keywords: const [
        'theme',
        'dark',
        'light',
        'amoled',
        'color',
        'language',
        'locale',
        'layout',
        'grid',
      ],
      searchEntries: () => searchCatalog.appearance,
      pageBuilder: () => const AppearanceSettingsPage(),
    );
    final playback = _Destination(
      id: _Page.playback,
      icon: Icons.play_circle_outline,
      iconColor: Colors.indigo,
      title: l10n.libraryPlayback,
      subtitle: builtInPlayer
          ? l10n.settingsPlaybackSubtitle
          : l10n.settingsPlaybackExternalSubtitle,
      hint: builtInPlayer ? l10n.settingsPlaybackHint : null,
      keywords: const ['player', 'audio', 'playback'],
      searchEntries: () => searchCatalog.playback,
      pageBuilder: () => const PlaybackSettingsPage(),
    );
    final lyrics = _Destination(
      id: _Page.lyrics,
      icon: Icons.lyrics_outlined,
      iconColor: Colors.cyan,
      title: l10n.settingsLyrics,
      subtitle: l10n.settingsLyricsSubtitle,
      hint: l10n.settingsLyricsHint,
      keywords: const ['lrc', 'synced', 'provider'],
      searchEntries: () => searchCatalog.lyrics,
      pageBuilder: () => const LyricsSettingsPage(),
    );
    final spoken = _Destination(
      id: _Page.spoken,
      icon: Icons.podcasts,
      iconColor: Colors.deepOrange,
      title: l10n.settingsSpokenSection,
      subtitle: l10n.settingsSpokenSubtitle,
      keywords: const ['podcast', 'audiobook', 'episode', 'radio'],
      searchEntries: () => searchCatalog.spoken,
      pageBuilder: () => const PodcastsSettingsPage(),
    );
    final library = _Destination(
      id: _Page.library,
      icon: Icons.library_music_outlined,
      iconColor: Colors.blue,
      title: l10n.settingsLocalLibrary,
      subtitle: l10n.settingsLocalLibrarySubtitle,
      hint: l10n.settingsLocalLibraryHint,
      keywords: const ['scan', 'local', 'duplicate'],
      searchEntries: () => searchCatalog.library,
      pageBuilder: () => const LibrarySettingsPage(),
    );
    final networkStorage = _Destination(
      id: _Page.networkStorage,
      icon: Icons.dns_outlined,
      iconColor: Colors.blueGrey,
      title: l10n.networkStorage,
      subtitle: 'SMB · WebDAV · HTTP(S) · Subsonic',
      hint: l10n.networkStorageHint,
      keywords: const ['nas', 'server', 'network', 'smb', 'webdav', 'http'],
      pageBuilder: () => const NetworkStorageScreen(),
    );
    final link = linkListed && (Platform.isAndroid || Platform.isIOS)
        ? _Destination(
            id: _Page.link,
            icon: Icons.devices,
            iconColor: Colors.deepPurple,
            title: l10n.linkSettingsTitle,
            subtitle: Platform.isAndroid
                ? l10n.dlnaLinkSubtitle
                : l10n.linkSettingsSubtitle,
            keywords: [
              'computer',
              'desktop',
              'pc',
              'mac',
              'phone',
              'device',
              'pair',
              'link',
              if (Platform.isAndroid) ...[
                l10n.dlnaTitle,
                'dlna',
                'upnp',
                'vlc',
                'tv',
              ],
            ],
            pageBuilder: () => const LinkSettingsPage(),
            beta: true,
          )
        : null;
    final linkDesktop = linkListed && isDesktopPlatform
        ? _Destination(
            id: _Page.linkDesktop,
            icon: Icons.phone_android,
            iconColor: Colors.lightBlue,
            title: l10n.linkDesktopSettingsTitle,
            subtitle: l10n.linkDesktopSettingsSubtitle,
            keywords: const [
              'phone',
              'mobile',
              'pair',
              'remote',
              'handoff',
              'subsonic',
            ],
            pageBuilder: () => const LinkDesktopSettingsPage(),
          )
        : null;
    final download = _Destination(
      id: _Page.download,
      icon: Icons.download_outlined,
      iconColor: Colors.green,
      title: l10n.settingsDownload,
      subtitle: l10n.settingsDownloadSubtitle,
      hint: l10n.settingsDownloadHint,
      keywords: const [
        'quality',
        'flac',
        'concurrent',
        'network',
        'wifi',
        'service',
        'region',
      ],
      searchEntries: () => searchCatalog.download,
      pageBuilder: () => const DownloadSettingsPage(),
    );
    final extensions = _Destination(
      id: _Page.extensions,
      icon: Icons.extension_outlined,
      iconColor: Colors.teal,
      title: l10n.settingsExtensions,
      subtitle: l10n.settingsExtensionsSubtitle,
      hint: l10n.settingsExtensionsHint,
      keywords: const ['plugin', 'provider', 'priority', 'store'],
      searchEntries: () => searchCatalog.extensions,
      pageBuilder: () => const ExtensionsPage(),
    );
    final files = _Destination(
      id: _Page.files,
      icon: Icons.folder_outlined,
      iconColor: Colors.orange,
      title: l10n.settingsFiles,
      subtitle: l10n.settingsFilesSubtitle,
      hint: l10n.settingsFilesHint,
      keywords: const [
        'saf',
        'storage',
        'folder',
        'filename',
        'path',
        'permission',
      ],
      searchEntries: () => searchCatalog.files,
      pageBuilder: () => const FilesSettingsPage(),
    );
    final metadata = _Destination(
      id: _Page.metadata,
      icon: Icons.sell_outlined,
      iconColor: Colors.amber,
      title: l10n.settingsMetadata,
      subtitle: l10n.settingsMetadataSubtitle,
      hint: l10n.settingsMetadataHint,
      keywords: const ['tag', 'cover', 'artwork', 'isrc', 'provider'],
      searchEntries: () => searchCatalog.metadata,
      pageBuilder: () => const MetadataSettingsPage(),
    );
    final app = _Destination(
      id: _Page.app,
      icon: Icons.tune_outlined,
      iconColor: Colors.blueGrey,
      title: l10n.settingsApp,
      subtitle: l10n.settingsAppSubtitle,
      hint: l10n.settingsAppHint,
      keywords: const ['update', 'channel', 'debug', 'logging'],
      searchEntries: () => searchCatalog.app,
      pageBuilder: () => const AppSettingsPage(),
    );
    final keyboard = isDesktopPlatform
        ? _Destination(
            id: _Page.keyboard,
            icon: Icons.keyboard_outlined,
            iconColor: Colors.blueGrey,
            title: l10n.settingsKeyboardShortcuts,
            subtitle: l10n.settingsKeyboardShortcutsSubtitle,
            keywords: const ['hotkey', 'keys', 'keybinding'],
            pageBuilder: () => const KeyboardShortcutsPage(),
          )
        : null;
    final cache = _Destination(
      id: _Page.cache,
      icon: Icons.storage_outlined,
      iconColor: Colors.indigo,
      title: l10n.settingsCache,
      subtitle: l10n.settingsCacheSubtitle,
      hint: l10n.settingsCacheHint,
      keywords: const ['clear', 'space', 'image', 'temp'],
      searchEntries: () => searchCatalog.cache,
      pageBuilder: () => const CacheManagementPage(),
    );
    final backup = _Destination(
      id: _Page.backup,
      icon: Icons.settings_backup_restore,
      iconColor: Colors.teal,
      title: l10n.settingsBackup,
      subtitle: l10n.settingsBackupSubtitle,
      keywords: const ['export', 'import', 'restore', 'json'],
      searchEntries: () => searchCatalog.backup,
      pageBuilder: () => const BackupRestorePage(),
    );
    final logs = _Destination(
      id: _Page.logs,
      icon: Icons.article_outlined,
      iconColor: Colors.brown,
      title: l10n.logTitle,
      subtitle: l10n.settingsLogsSubtitle,
      hint: l10n.settingsLogsHint,
      keywords: const ['debug', 'error', 'report'],
      searchEntries: () => searchCatalog.logs,
      pageBuilder: () => const LogScreen(),
    );
    final about = _Destination(
      id: _Page.about,
      icon: Icons.info_outline,
      iconColor: Colors.grey,
      title: l10n.settingsAbout,
      subtitle: '${l10n.aboutVersion} ${AppInfo.displayVersion}',
      keywords: const ['version', 'license', 'contributor'],
      searchEntries: () => searchCatalog.about,
      pageBuilder: () => const AboutPage(),
    );
    final sources = _Group(
      title: l10n.settingsGroupYourMusic,
      destinations: [library, networkStorage, ?link, ?linkDesktop],
    );
    final groups = [
      if (builtInPlayer) ...[
        _Group(
          title: l10n.settingsGroupLookAndSound,
          destinations: [appearance, playback, lyrics, spoken],
        ),
        sources,
        _Group(
          title: l10n.settingsGroupDownloads,
          destinations: [download, extensions, files, metadata],
        ),
      ] else ...[
        // Download focus: what shapes a download leads the list.
        _Group(
          title: l10n.settingsGroupDownloads,
          destinations: [download, files, metadata, lyrics, extensions],
        ),
        sources,
        _Group(
          title: l10n.settingsGroupLookAndSound,
          destinations: [appearance, playback],
        ),
      ],
      _Group(
        title: l10n.settingsGroupAppAndData,
        destinations: [app, ?keyboard, cache, backup],
      ),
      // Support sits with the pages about the app, after the settings.
      _Group(
        title: l10n.settingsGroupHelp,
        destinations: [logs, donate, about],
      ),
    ];
    // The list changes with the player choice; the open category stays open.
    final previous = _cachedGroups;
    if (previous != null && _selected != _profileSelection) {
      final open = _selected == _unlistedSelection
          ? _unlisted
          : [
              for (final group in previous) ...group.destinations,
            ].elementAtOrNull(_selected);
      final index = [
        for (final group in groups) ...group.destinations,
      ].indexWhere((destination) => destination.id == open?.id);
      if (index >= 0) {
        _selected = index;
        _unlisted = null;
      } else if (open != null) {
        _selected = _unlistedSelection;
        _unlisted = open;
      }
    }
    _cachedLocalizations = l10n;
    _cachedBuiltInPlayer = builtInPlayer;
    _cachedShowsRadioTab = settings.showsRadioTab;
    _cachedLinkListed = linkListed;
    _cachedMornye = mornye;
    _cachedHolidaySeason = holidaySeason;
    _cachedGroups = groups;
    return groups;
  }

  /// With an external player the Playback page holds only this choice, so
  /// the phone list offers it as a row.
  void _choosePlayer() {
    final l10n = context.l10n;
    showAppChoiceSheet<String>(
      context: context,
      title: l10n.sectionPlayer,
      subtitle: l10n.playbackExternalHidden,
      selected: ref.read(settingsProvider).playerMode,
      choices: [
        AppChoice(
          'external',
          Icons.open_in_new,
          l10n.libraryExternalPlayer,
          subtitle: l10n.libraryExternalPlayerSubtitle,
        ),
        AppChoice(
          'internal',
          Icons.play_circle_outline,
          l10n.libraryBuiltInPreviewPlayer,
          subtitle: l10n.libraryBuiltInPreviewPlayerSubtitle,
        ),
      ],
      onSelected: (mode) =>
          ref.read(settingsProvider.notifier).setPlayerMode(mode),
    );
  }

  bool _isPlayerChoice(_Destination destination) =>
      destination.id == _Page.playback &&
      !ref.read(settingsProvider).usesBuiltInPlayer;

  Future<void> _navigateTo(
    BuildContext context,
    Widget page, {
    String? targetLabel,
  }) async {
    _searchFocusNode.unfocus();
    _searchFocusNode.canRequestFocus = false;
    FocusManager.instance.primaryFocus?.unfocus();
    final destination = targetLabel == null
        ? page
        : SettingsSearchHighlightScope(targetLabel: targetLabel, child: page);
    // A category covers the bar at the bottom; beside a rail it stays in
    // the pane.
    final coversBar =
        !widget.asPage &&
        !isDesktopPlatform &&
        !useMaterialNavigationRailForWidth(MediaQuery.sizeOf(context).width);
    await Navigator.of(
      context,
      rootNavigator: coversBar,
    ).push(slidePageRoute<void>(page: MornyeSettingsTheme(child: destination)));
    if (!mounted) return;

    // A route's focus scope remembers its previously focused child. Keep the
    // search field out of that restoration cycle while the child page is open,
    // then re-enable it without requesting focus when Settings becomes active.
    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocusNode.canRequestFocus = true;
      _searchFocusNode.unfocus();
    });
  }

  Color _iconColorFor(_Destination destination) => context.isMornye
      ? destination.iconColor[Theme.of(context).brightness == Brightness.dark
            ? 300
            : 800]!
      : Theme.of(context).colorScheme.onSurfaceVariant;

  Widget _itemFor(_Destination destination, {required bool showDivider}) {
    if (_isPlayerChoice(destination)) {
      return SettingsItem(
        key: const ValueKey('settings-player-choice'),
        icon: destination.icon,
        iconColor: _iconColorFor(destination),
        showIconInMornye: true,
        title: context.l10n.sectionPlayer,
        subtitle: context.l10n.libraryExternalPlayer,
        showDivider: showDivider,
        onTap: _choosePlayer,
      );
    }
    return SettingsItem(
      icon: destination.icon,
      iconColor: _iconColorFor(destination),
      showIconInMornye: true,
      title: destination.title,
      titleTrailing: destination.beta ? const BetaBadge() : null,
      // Material lists the categories as one short run of titles; search
      // still matches what the subtitles name.
      subtitle: context.isMornye || materialRefreshedLayout(context)
          ? null
          : destination.subtitle,
      showDivider: showDivider,
      onTap: () => _navigateTo(context, destination.pageBuilder()),
    );
  }

  /// A Material phone's row: a round badge, the title and one plain line.
  Widget _categoryRowFor(_Destination destination) {
    if (_isPlayerChoice(destination)) {
      return SettingsCategoryRow(
        key: const ValueKey('settings-player-choice'),
        icon: destination.icon,
        title: context.l10n.sectionPlayer,
        description: context.l10n.libraryExternalPlayer,
        onTap: _choosePlayer,
      );
    }
    return SettingsCategoryRow(
      icon: destination.icon,
      title: destination.title,
      titleTrailing: destination.beta ? const BetaBadge() : null,
      description: destination.hint ?? destination.subtitle,
      onTap: () => _navigateTo(context, destination.pageBuilder()),
    );
  }

  Widget _searchItemFor(_SearchResult result, {required bool showDivider}) {
    final entry = result.entry;
    if (entry == null) {
      return _itemFor(result.destination, showDivider: showDivider);
    }

    return SettingsItem(
      key: ValueKey(
        'settings-search:${result.destination.title}:${entry.title}',
      ),
      icon: entry.icon,
      iconColor: _iconColorFor(result.destination),
      showIconInMornye: true,
      title: entry.title,
      subtitle: result.destination.title,
      showDivider: showDivider,
      onTap: _isPlayerChoice(result.destination)
          ? _choosePlayer
          : () => _navigateTo(
              context,
              result.destination.pageBuilder(),
              targetLabel: entry.targetLabel,
            ),
    );
  }

  /// Content pane width from which desktop Settings shows its categories
  /// beside the selected page.
  static const double listDetailMinWidth = 720;

  /// The same on a tablet: Material's expanded window class, so a portrait
  /// tablet keeps one pane and a landscape one shows two.
  static const double listDetailMinTouchWidth = 840;

  /// The widest a Material page beside the categories runs: past it the
  /// page's own rows would center, so the spare room goes to the far end.
  static const double detailColumnWidth = desktopMaterialContentMaxWidth;

  @override
  Widget build(BuildContext context) {
    // The list and its search leave out built-in player settings while
    // another app plays the music.
    final builtInPlayer = ref.watch(
      settingsProvider.select((s) => s.usesBuiltInPlayer),
    );
    ref.watch(settingsProvider.select((s) => s.showsRadioTab));
    ref.watch(holidaySeasonProvider);
    if (!Platform.isAndroid && !builtInPlayer) {
      ref.watch(settingsLinkInUseProvider);
    }
    // Settings keeps the desktop scrollbar: without a wheel, a mouse has no
    // other way to reach the lower categories and rows.
    if (!_supportsListDetail(context)) return _buildList(context);
    Widget? wide;
    bool? wideMornye;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= _listDetailWidth()) {
          final mornye = context.isMornye;
          if (wide == null || wideMornye != mornye) {
            wideMornye = mornye;
            wide = _buildListDetail(context);
          }
          return wide!;
        }
        // Not cached: the list reads strings and insets from this context.
        return _buildList(context);
      },
    );
  }

  /// Selects the category at [index] (or [_profileSelection]) for the
  /// detail pane. Selecting the open category again returns its pane to the
  /// top page.
  void _select(int index, {String? target}) {
    _searchFocusNode.unfocus();
    if (index == _selected && target == null && _selectedTarget == null) {
      _detailNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() {
      _selected = index;
      _selectedTarget = target;
      _unlisted = null;
      _detailNavigatorKey = GlobalKey<NavigatorState>();
      _fadeDetail = true;
    });
  }

  Widget _detailPage() {
    final Widget page;
    if (_selected == _profileSelection) {
      final profile = ref.read(userProfileProvider).value;
      page = profile == null
          ? const SizedBox.shrink()
          : ProfileSettingsPage(profile: profile);
    } else {
      final destinations = [
        for (final group in _groups(context)) ...group.destinations,
      ];
      final unlisted = _unlisted;
      page =
          (_selected == _unlistedSelection && unlisted != null
                  ? unlisted
                  : destinations[_selected.clamp(0, destinations.length - 1)])
              .pageBuilder();
    }
    final target = _selectedTarget;
    return MornyeSettingsTheme(
      child: target == null
          ? page
          : SettingsSearchHighlightScope(targetLabel: target, child: page),
    );
  }

  /// Material fades a new category's page in on the fast effects spring.
  /// Keyed by the navigator key, so each category mounts one fresh navigator
  /// and the previous one leaves at once; the two never share the pane.
  /// Mornye keeps the source-list cut, and reduced motion cuts too.
  Widget _detailFade(BuildContext context, Widget navigator) {
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return TweenAnimationBuilder<double>(
      key: ObjectKey(_detailNavigatorKey),
      tween: Tween<double>(
        begin: _fadeDetail && fade.duration > Duration.zero ? 0 : 1,
        end: 1,
      ),
      duration: fade.duration,
      curve: fade.curve,
      builder: (context, opacity, child) => Opacity(
        key: const ValueKey('settings-detail-fade'),
        opacity: opacity,
        child: child,
      ),
      child: navigator,
    );
  }

  /// Desktop Settings: categories on the leading side and the selected page
  /// beside them, whose own links open inside the detail pane. Material
  /// follows the M3 list-detail layout; Mornye follows the System Settings
  /// sidebar.
  Widget _buildListDetail(BuildContext context) {
    final mornye = context.isMornye;
    return MornyeSettingsTheme(
      child: Builder(
        builder: (context) {
          final theme = Theme.of(context);
          final listWidth = mornye ? 260.0 : 320.0;
          final rtl = Directionality.of(context) == TextDirection.rtl;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The page beside the list keeps it clear of the window
              // buttons, except in a right-to-left language.
              DesktopWindowButtonRoom.pane(
                context,
                rightInset: rtl ? 0 : detailColumnWidth,
                child: SizedBox(
                  key: const ValueKey('settings-category-list'),
                  width: listWidth,
                  // One colour with the page beside it, never a strip.
                  child: Material(
                    color: theme.scaffoldBackgroundColor,
                    child: ValueListenableBuilder(
                      valueListenable: _query,
                      builder: (context, value, _) =>
                          _buildCategoryList(context, value),
                    ),
                  ),
                ),
              ),
              if (mornye)
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: MornyeTheme.metadataDividerColor(context),
                ),
              Expanded(
                child: ClipRect(
                  child: Builder(
                    builder: (context) {
                      Widget detailChild = Semantics(
                        container: true,
                        child: _detailFade(
                          context,
                          HeroControllerScope.none(
                            child: Navigator(
                              key: _detailNavigatorKey,
                              onGenerateInitialRoutes: (_, _) => [
                                PageRouteBuilder<void>(
                                  transitionDuration: Duration.zero,
                                  reverseTransitionDuration: Duration.zero,
                                  pageBuilder: (_, _, _) => _detailPage(),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                      // A tablet's back gesture closes the pane's pages
                      // first, while Settings is the tab shown.
                      if (!isDesktopPlatform) {
                        final pane = detailChild;
                        detailChild = Builder(
                          builder: (context) => NavigatorPopHandler<Object?>(
                            enabled: TickerMode.valuesOf(context).enabled,
                            onPopWithResult: (_) =>
                                _detailNavigatorKey.currentState?.maybePop(),
                            child: pane,
                          ),
                        );
                      }
                      return LayoutBuilder(
                        builder: (context, constraints) {
                          final mediaQuery = MediaQuery.of(context);
                          // A computer's page fills the pane up to a column
                          // width. Mornye centers it beyond that; Material
                          // keeps it beside the categories.
                          final width = !mornye
                              ? min(constraints.maxWidth, detailColumnWidth)
                              : MornyeSettingsTheme.desktopList(context)
                              ? min(
                                  constraints.maxWidth,
                                  MornyeSettingsTheme.desktopColumnWidth,
                                )
                              : constraints.maxWidth;
                          final beside = constraints.maxWidth - width;
                          // Pages measure the detail pane, not the window.
                          return Align(
                            alignment: mornye
                                ? Alignment.center
                                : AlignmentDirectional.centerStart,
                            child: SizedBox(
                              width: width,
                              child: MediaQuery(
                                data: mediaQuery.copyWith(
                                  size: Size(width, constraints.maxHeight),
                                ),
                                // A semantics container keeps the detail
                                // routes' modal barriers from hiding the
                                // category list.
                                child: DesktopWindowButtonRoom.pane(
                                  context,
                                  rightInset:
                                      (rtl ? listWidth : 0) +
                                      (mornye
                                          ? beside / 2
                                          : rtl
                                          ? 0
                                          : beside),
                                  child: detailChild,
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCategoryList(BuildContext context, String value) {
    final mornye = context.isMornye;
    final theme = Theme.of(context);
    final query = SettingsSearchQuery(value);
    final groups = _groups(context);
    final destinations = [for (final group in groups) ...group.destinations];

    Widget categoryRow(
      _Destination destination, {
      bool first = true,
      bool last = true,
    }) {
      final index = destinations.indexOf(destination);
      return _CategoryRow(
        key: ValueKey('settings-category:${destination.title}'),
        first: first,
        last: last,
        leading: _CategoryIcon(
          icon: destination.icon,
          color: destination.iconColor,
          selected: index == _selected,
        ),
        title: destination.title,
        selected: index == _selected,
        onTap: () => _select(index),
      );
    }

    final children = <Widget>[
      if (!mornye)
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            max(12, DesktopWindowButtonRoom.leadingOf(context)),
            20,
            12,
            12,
          ),
          child: Semantics(
            header: true,
            child: Text(
              context.l10n.settingsTitle,
              style: theme.textTheme.headlineSmall,
            ),
          ),
        ),
      Padding(
        padding: EdgeInsets.only(top: mornye ? 12 : 0, bottom: 12),
        child: AppSearchField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          hintText: context.l10n.settingsSearchHint,
          clearTooltip: context.l10n.dialogClear,
          samplesBackdrop: false,
          compact: MornyeSettingsTheme.desktopList(context),
          onChanged: (value) => _query.value = value,
          onClear: () => _query.value = '',
        ),
      ),
      _RouteSettled(
        builder: (context, settled) => Consumer(
          builder: (context, ref, _) {
            final profile = ref.watch(userProfileProvider).value;
            final named = profile?.name.isNotEmpty == true;
            final traits = profileTraitLine(
              context,
              _profileTraits(ref, settled: settled),
            );
            return _CategoryRow(
              key: const ValueKey('settings-category:profile'),
              leading: ProfileAvatar(
                name: profile?.name ?? '',
                photoPath: profile?.photoPath,
                size: MornyeSettingsTheme.desktopList(context)
                    ? 28
                    : mornye
                    ? 36
                    : 40,
              ),
              title: named ? profile!.name : context.l10n.profileSetUp,
              subtitle: traits ?? context.l10n.profileEdit,
              selected: _selected == _profileSelection,
              onTap: profile == null ? null : () => _select(_profileSelection),
            );
          },
        ),
      ),
    ];

    if (query.isEmpty) {
      for (final group in groups) {
        // Material names each group, as the phone list does.
        children.add(
          !mornye && group.title != null
              ? _CategoryHeading(title: group.title!)
              : SizedBox(
                  height: MornyeSettingsTheme.desktopList(context)
                      ? 10
                      : mornye
                      ? 16
                      : 12,
                ),
        );
        final last = group.destinations.length - 1;
        for (final (index, destination) in group.destinations.indexed) {
          children.add(
            categoryRow(destination, first: index == 0, last: index == last),
          );
        }
      }
    } else {
      final matches = _SearchResult.find(destinations, query);
      children.add(const SizedBox(height: 12));
      if (matches.isEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              context.l10n.settingsSearchNoResults(value.trim()),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      }
      for (final (position, result) in matches.indexed) {
        final first = position == 0;
        final last = position == matches.length - 1;
        final entry = result.entry;
        if (entry == null) {
          children.add(
            categoryRow(result.destination, first: first, last: last),
          );
          continue;
        }
        final index = destinations.indexOf(result.destination);
        children.add(
          _CategoryRow(
            key: ValueKey(
              'settings-search:${result.destination.title}:${entry.title}',
            ),
            first: first,
            last: last,
            leading: _CategoryIcon(
              icon: entry.icon,
              color: result.destination.iconColor,
              selected: false,
            ),
            title: entry.title,
            subtitle: result.destination.title,
            selected: false,
            onTap: () => _select(index, target: entry.targetLabel),
          ),
        );
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      children: children,
    );
  }

  Widget _listBody(
    BuildContext context,
    List<_Group> groups,
    EdgeInsets margin,
    String value,
  ) {
    final query = SettingsSearchQuery(value);
    if (query.isEmpty) {
      // Every Material size names its groups; a tablet in portrait and a
      // narrow window keep the phone's one column.
      final refreshed = materialRefreshedLayout(context);
      Widget card(_Group group) {
        if (refreshed) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (group.title case final title?)
                SettingsSectionHeader(title: title),
              SettingsGroup(
                margin: margin,
                connected: true,
                children: [
                  for (final destination in group.destinations)
                    _categoryRowFor(destination),
                ],
              ),
            ],
          );
        }
        return SettingsGroup(
          margin: margin,
          children: [
            for (var i = 0; i < group.destinations.length; i++)
              _itemFor(
                group.destinations[i],
                showDivider: i != group.destinations.length - 1,
              ),
          ],
        );
      }

      // Material's taller rows leave whole groups beyond the viewport.
      // The shorter Mornye rows often fit in the viewport and its cache.
      // Building those cards up front keeps the sheet's opening frame light.
      if (context.isMornye) {
        return SliverMainAxisGroup(
          slivers: [
            for (final group in groups) SliverToBoxAdapter(child: card(group)),
          ],
        );
      }
      return SliverList.builder(
        itemCount: groups.length,
        addSemanticIndexes: false,
        itemBuilder: (_, index) => card(groups[index]),
      );
    }

    final matches = _SearchResult.find(
      groups.expand((group) => group.destinations),
      query,
    );
    if (matches.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(context.tokens.gapXl),
          child: Text(
            context.l10n.settingsSearchNoResults(value.trim()),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return SliverSettingsGroup(
      margin: margin,
      itemCount: matches.length,
      itemBuilder: (context, index) => _searchItemFor(
        matches[index],
        showDivider: index != matches.length - 1,
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final tokens = context.tokens;
    final wideInset = wideListInset(context);
    final groups = _groups(context);
    final margin = EdgeInsets.fromLTRB(
      tokens.gapLg + wideInset,
      context.isMornye ? 12 : tokens.gapSm,
      tokens.gapLg + wideInset,
      context.isMornye ? 12 : tokens.gapSm,
    );

    return MornyeSettingsTheme(
      child: CustomScrollView(
        slivers: [
          if (widget.asPage)
            AppSliverHeader.page(title: context.l10n.settingsTitle)
          else
            AppSliverHeader.tabRoot(
              title: context.l10n.settingsTitle,
              alignToContent: true,
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                tokens.gapLg + wideInset,
                tokens.gapSm,
                tokens.gapLg + wideInset,
                tokens.gapSm,
              ),
              child: AppSearchField(
                controller: _searchController,
                focusNode: _searchFocusNode,
                hintText: context.l10n.settingsSearchHint,
                clearTooltip: context.l10n.dialogClear,
                samplesBackdrop: false,
                onChanged: (value) => _query.value = value,
                onClear: () => _query.value = '',
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: _RouteSettled(
              builder: (context, settled) => Consumer(
                builder: (context, ref, _) {
                  final profile = ref.watch(userProfileProvider).value;
                  final traits = profileTraitLine(
                    context,
                    _profileTraits(ref, settled: settled),
                  );
                  if (materialRefreshedLayout(context)) {
                    return _QuietProfileCard(
                      margin: margin,
                      name: profile?.name ?? '',
                      photoPath: profile?.photoPath,
                      supporting: traits ?? context.l10n.profileEdit,
                      onTap: profile == null
                          ? null
                          : () => _navigateTo(
                              context,
                              ProfileSettingsPage(profile: profile),
                            ),
                    );
                  }
                  return SettingsGroup(
                    margin: margin,
                    children: [
                      ListTile(
                        // The arrow stands over those of the rows below.
                        contentPadding: const EdgeInsetsDirectional.fromSTEB(
                          20,
                          16,
                          16,
                          16,
                        ),
                        leading: ProfileAvatar(
                          name: profile?.name ?? '',
                          photoPath: profile?.photoPath,
                          size: 64,
                        ),
                        title: Text(
                          profile?.name.isNotEmpty == true
                              ? profile!.name
                              : context.l10n.profileSetUp,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        subtitle: traits != null
                            ? Text(
                                traits,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : profile?.name.isNotEmpty == true ||
                                  profile?.photoPath?.isNotEmpty == true
                            ? null
                            : Text(context.l10n.profileEdit),
                        trailing: RowChevron(
                          size: context.tokens.rowChevronSize,
                        ),
                        onTap: profile == null
                            ? null
                            : () => _navigateTo(
                                context,
                                ProfileSettingsPage(profile: profile),
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: _query,
            builder: (context, value, _) =>
                _listBody(context, groups, margin, value),
          ),
          const NavBarSliverSpacer(),
          const SliverFillRemaining(hasScrollBody: false, child: SizedBox()),
        ],
      ),
    );
  }
}

/// The traits the profile row showed last, kept for the next visit.
List<ProfileTraitFact> _lastProfileTraits = const [];

/// The listener's traits for the profile row. Reading them totals the
/// whole listening record, so it waits until [settled].
List<ProfileTraitFact> _profileTraits(WidgetRef ref, {required bool settled}) {
  if (!settled) return _lastProfileTraits;
  final traits = ref.watch(profileTraitsProvider).value;
  if (traits != null) _lastProfileTraits = traits;
  return traits ?? _lastProfileTraits;
}

/// Builds with `settled` false until the route around it has come in, so
/// heavy reads stay out of the page's transition.
class _RouteSettled extends StatefulWidget {
  const _RouteSettled({required this.builder});

  final Widget Function(BuildContext context, bool settled) builder;

  @override
  State<_RouteSettled> createState() => _RouteSettledState();
}

class _RouteSettledState extends State<_RouteSettled> {
  ModalRoute<Object?>? _route;
  bool _bound = false;
  bool _settled = false;

  /// Shown and done with its transition. A pushed route is first laid out
  /// offstage, where its animation reads as complete.
  bool get _cameIn {
    final route = _route;
    final animation = route?.animation;
    return route == null ||
        animation == null ||
        !route.offstage && animation.isCompleted;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_settled) return;
    final route = ModalRoute.of(context);
    if (_bound && identical(route, _route)) return;
    _bound = true;
    _route?.animation?.removeStatusListener(_changed);
    _route = route;
    if (_cameIn) {
      _settled = true;
      return;
    }
    route!.animation!.addStatusListener(_changed);
    // Coming on stage tells no one when the animation is already complete.
    if (route.offstage) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _changed(null));
    }
  }

  void _changed(AnimationStatus? _) {
    if (_settled || !mounted || !_cameIn) return;
    _route?.animation?.removeStatusListener(_changed);
    setState(() => _settled = true);
  }

  @override
  void dispose() {
    _route?.animation?.removeStatusListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _settled);
}

/// The profile on a Material phone's Settings: one quiet card with the
/// avatar, the name in bold and one supporting line.
class _QuietProfileCard extends StatelessWidget {
  const _QuietProfileCard({
    required this.margin,
    required this.name,
    required this.photoPath,
    required this.supporting,
    required this.onTap,
  });

  final EdgeInsetsGeometry margin;
  final String name;
  final String? photoPath;
  final String supporting;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = context.tokens;
    // The fill and corner of the groups below, so the card reads as one of them.
    return Padding(
      padding: margin,
      // The card gives under the finger, as the rows below it do.
      child: PhonePressGive(
        enabled: onTap != null,
        child: Material(
          color: settingsGroupColor(context),
          borderRadius: tokens.borderRadiusCard,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                tokens.gapLg,
                tokens.gapLg,
                tokens.gapMd,
                tokens.gapLg,
              ),
              child: Row(
                children: [
                  ProfileAvatar(name: name, photoPath: photoPath, size: 52),
                  SizedBox(width: tokens.gapLg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isNotEmpty ? name : context.l10n.profileSetUp,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          supporting,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: tokens.gapSm),
                  AppIcon(
                    Icons.chevron_right,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A category in the desktop settings list. Material lays each group out as
/// an expressive connected list, like the settings pages beside it, and
/// marks the selected row with a fully rounded `secondaryContainer` tile;
/// Mornye fills it with a quiet gray like the System Settings sidebar.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    super.key,
    required this.leading,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.first = true,
    this.last = true,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;

  /// The row's place in its Material connected group.
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    // A computer's row is the app sidebar's: 13 pt in a 30 pt row.
    final desktop = MornyeSettingsTheme.desktopList(context);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final radius = mornye
        ? BorderRadius.circular(8)
        : selected
        ? BorderRadius.circular(context.tokens.radiusCard)
        : connectedRowRadius(context, first: first, last: last);
    // Mornye selects with the app sidebar's quiet gray fill, so the colored
    // category tiles keep their own color.
    final dark = colorScheme.brightness == Brightness.dark;
    final mornyeFill = colorScheme.onSurface.withValues(
      alpha: dark ? 0.12 : 0.08,
    );
    final foreground = selected && !mornye
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurface;
    final secondary = selected
        ? foreground.withValues(alpha: 0.8)
        : colorScheme.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.only(bottom: mornye || !last ? 2 : 0),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected
              ? (mornye ? mornyeFill : colorScheme.secondaryContainer)
              : (mornye ? Colors.transparent : settingsGroupColor(context)),
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            hoverColor: mornye
                ? colorScheme.onSurface.withValues(alpha: 0.05)
                : null,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: desktop
                    ? 30
                    : mornye
                    ? 36
                    : 56,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: mornye ? 8 : 16,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    IconTheme.merge(
                      data: IconThemeData(color: foreground),
                      child: leading,
                    ),
                    SizedBox(
                      width: desktop
                          ? 8
                          : mornye
                          ? 10
                          : 12,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style:
                                (desktop
                                        // The app sidebar's 13 pt.
                                        ? textTheme.bodyLarge?.copyWith(
                                            fontSize: 13,
                                          )
                                        : mornye
                                        ? textTheme.bodyMedium
                                        : textTheme.labelLarge)
                                    ?.copyWith(
                                      color: foreground,
                                      fontWeight: selected
                                          ? (mornye
                                                ? FontWeight.w600
                                                : FontWeight.w700)
                                          : null,
                                    ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              style: textTheme.bodySmall?.copyWith(
                                color: secondary,
                                fontSize: desktop ? 11 : null,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The name of a group of categories in the Material list beside a page,
/// lined up with the row titles below it.
class _CategoryHeading extends StatelessWidget {
  const _CategoryHeading({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Semantics(
        header: true,
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// A category glyph: Material's plain icon, or Mornye's white symbol on a
/// tile in the category's color, as in System Settings.
class _CategoryIcon extends StatelessWidget {
  const _CategoryIcon({
    required this.icon,
    required this.color,
    required this.selected,
  });

  final IconData icon;
  final MaterialColor color;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (!context.isMornye) {
      return AppIcon.adaptive(
        icon,
        size: 24,
        color: selected
            ? colorScheme.onSecondaryContainer
            : colorScheme.onSurfaceVariant,
      );
    }
    final desktop = MornyeSettingsTheme.desktopList(context);
    return Container(
      width: desktop ? 20 : 24,
      height: desktop ? 20 : 24,
      decoration: BoxDecoration(
        color: color[600],
        borderRadius: BorderRadius.circular(desktop ? 5 : 6),
      ),
      alignment: Alignment.center,
      child: AppIcon.adaptive(
        icon,
        size: desktop ? 13 : 15,
        color: Colors.white,
      ),
    );
  }
}
