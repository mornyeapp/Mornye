import 'dart:async';
import 'dart:io';
import 'dart:math' show max, min;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/lock_player_look.dart' show hasLockPlayer;
import 'package:mornye/providers/lyrics_translation_provider.dart'
    show lyricsAiKeyProvider;
import 'package:mornye/providers/profile_overview_provider.dart'
    show ProfileTraitFact, profileTraitsProvider;
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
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
import 'package:mornye/screens/settings/lock_player_settings_page.dart';
import 'package:mornye/screens/settings/log_screen.dart';
import 'package:mornye/screens/settings/lyrics_settings_page.dart';
import 'package:mornye/screens/settings/podcasts_settings_page.dart';
import 'package:mornye/screens/settings/metadata_settings_page.dart';
import 'package:mornye/screens/settings/outside_settings_page.dart';
import 'package:mornye/screens/settings/places/place_parts.dart'
    show settingsLinkInUseProvider;
import 'package:mornye/screens/settings/places/settings_places_root.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/screens/repo_tab.dart';
import 'package:mornye/screens/settings/tv_idle_settings_page.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/services/cache_overview.dart';
import 'package:mornye/services/frame_boost.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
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
import 'package:mornye/widgets/mornye_page_sheet.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/tv/tv_cells.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv/tv_room_shell.dart';
import 'package:mornye/widgets/tv_focus_traversal.dart';

part 'settings_tab_tv.dart';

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
  outside,
  lockPlayer,
  tvIdle,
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
  const _Group(this.destinations);

  final List<_Destination> destinations;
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

  /// Content pane width from which desktop Settings shows its categories
  /// beside the selected page.
  static const double listDetailMinWidth = 720;

  /// The least size of a tablet's sheet with the same two panes.
  static const Size sheetPanesMinSize = Size(640, 480);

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
  bool? _cachedSongMixer;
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

  /// Waits to read what the Storage and lyrics pages open with.
  Timer? _measuring;

  /// A computer shows the categories beside the open page once the window
  /// has room for both.
  bool get _supportsListDetail => !widget.asPage && isDesktopPlatform;

  /// Whether Mornye's sheet is wide enough for the categories beside the open
  /// page, as on a tablet. Not measured from the room the keyboard leaves.
  bool _sheetPanes(BuildContext context) {
    if (isDesktopPlatform || isAndroidTv) return false;
    if (MornyePageSheetScope.maybeOf(context) == null) return false;
    final size = MediaQuery.sizeOf(context);
    const least = SettingsTab.sheetPanesMinSize;
    return size.width >= least.width && size.height >= least.height;
  }

  /// Scrolls the page beside the categories, whose top moves the sheet too.
  ScrollController? _detailScroll;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measuring ??= Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      // The places of Material measure on their own.
      if (!materialRefreshedLayout(context)) {
        unawaited(ref.read(cacheOverviewProvider.notifier).ensure());
      }
      // The lyrics pages name the provider once its key is known.
      ref.read(
        lyricsAiKeyProvider(ref.read(settingsProvider).lyricsAiProvider),
      );
    });
    if (_supportsListDetail && !materialRefreshedLayout(context)) {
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
    _measuring?.cancel();
    ShellNavigationService.unregisterSettingsDetailNavigator(this);
    _detailScroll?.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _query.dispose();
    super.dispose();
  }

  /// Related destinations share one card.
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
    final songMixer = ref.read(songPartsSupportedProvider);
    if (identical(_cachedLocalizations, l10n) &&
        _cachedBuiltInPlayer == builtInPlayer &&
        _cachedShowsRadioTab == settings.showsRadioTab &&
        _cachedLinkListed == linkListed &&
        _cachedMornye == mornye &&
        _cachedHolidaySeason == holidaySeason &&
        _cachedSongMixer == songMixer &&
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
      performanceMode: ref.read(frameBoostSupportedProvider),
      songMixer: songMixer,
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
      keywords: const ['update', 'channel', 'debug', 'logging'],
      searchEntries: () => searchCatalog.app,
      pageBuilder: () => const AppSettingsPage(),
    );
    // A TV shows no notifications or widgets.
    final outside = isAndroidTv
        ? null
        : _Destination(
            id: _Page.outside,
            icon: Icons.notifications_outlined,
            iconColor: Colors.red,
            title: l10n.outsideTitle,
            subtitle: l10n.outsideSubtitle,
            keywords: const ['notification', 'widget', 'alert'],
            searchEntries: () => searchCatalog.outside,
            pageBuilder: () => const OutsideSettingsPage(),
          );
    final lockPlayer = builtInPlayer && hasLockPlayer
        ? _Destination(
            id: _Page.lockPlayer,
            icon: isDesktopPlatform
                ? Icons.computer
                : Icons.screen_lock_portrait_outlined,
            iconColor: Colors.indigo,
            title: isDesktopPlatform
                ? l10n.lockPlayerIdleTitle
                : l10n.lockPlayerTitle,
            subtitle: isDesktopPlatform
                ? l10n.lockPlayerIdleSubtitle
                : l10n.lockPlayerSubtitle,
            keywords: const ['lock screen', 'always on', 'screensaver'],
            searchEntries: () => searchCatalog.lockPlayer,
            pageBuilder: () => const LockPlayerSettingsPage(),
          )
        : null;
    final tvIdle = builtInPlayer && tvRoom(context)
        ? _Destination(
            id: _Page.tvIdle,
            icon: Icons.bedtime_outlined,
            iconColor: Colors.indigo,
            title: l10n.lockPlayerIdleTitle,
            subtitle: '',
            pageBuilder: () => const TvIdleSettingsPage(),
          )
        : null;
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
    final sources = _Group([library, networkStorage, ?link, ?linkDesktop]);
    final groups = [
      if (builtInPlayer) ...[
        _Group([appearance, playback, lyrics, spoken]),
        sources,
        _Group([download, extensions, files, metadata]),
      ] else ...[
        // Download focus: what shapes a download leads the list.
        _Group([download, files, metadata, lyrics, extensions]),
        sources,
        _Group([appearance, playback]),
      ],
      _Group([app, ?outside, ?lockPlayer, ?tvIdle, ?keyboard, cache, backup]),
      // Support sits with the pages about the app, after the settings.
      _Group([logs, donate, about]),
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
    _cachedSongMixer = songMixer;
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
      // Search still matches what the subtitles name.
      subtitle: context.isMornye ? null : destination.subtitle,
      showDivider: showDivider,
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

  @override
  Widget build(BuildContext context) {
    // Material opens on the places; Mornye and a TV keep the categories.
    if (materialRefreshedLayout(context)) {
      return SettingsPlacesRoot(asPage: widget.asPage);
    }
    // The list and its search leave out built-in player settings while
    // another app plays the music.
    final builtInPlayer = ref.watch(
      settingsProvider.select((s) => s.usesBuiltInPlayer),
    );
    ref.watch(settingsProvider.select((s) => s.showsRadioTab));
    ref.watch(holidaySeasonProvider);
    ref.watch(songPartsSupportedProvider);
    if (!Platform.isAndroid && !builtInPlayer) {
      ref.watch(settingsLinkInUseProvider);
    }
    if (!widget.asPage && tvRoom(context)) return _buildTv(context);
    // Settings keeps the desktop scrollbar: without a wheel, a mouse has no
    // other way to reach the lower categories and rows.
    if (_sheetPanes(context)) return _buildSheetPanes(context);
    if (!_supportsListDetail) return _buildList(context);
    Widget? wide;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= SettingsTab.listDetailMinWidth) {
          return wide ??= _buildListDetail(context);
        }
        // Not cached: the list reads strings and insets from this context.
        return _buildList(context);
      },
    );
  }

  Widget _buildTv(BuildContext context) {
    final l10n = context.l10n;
    final profile = ref.watch(userProfileProvider).value;
    final name = profile?.name ?? '';
    final store = ref.watch(
      settingsProvider.select((s) => s.showExtensionStore),
    );
    return _TvSettings(
      first: _Page.appearance,
      categories: [
        (
          id: 'profile',
          title: name.isEmpty ? l10n.profileSetUp : name,
          leading: (_) => ProfileAvatar(
            name: name,
            photoPath: profile?.photoPath,
            size: 28,
          ),
          page: () => profile == null
              ? const SizedBox.shrink()
              : ProfileSettingsPage(profile: profile),
        ),
        for (final group in _groups(context))
          for (final destination in group.destinations) ...[
            (
              id: destination.id,
              title: destination.title,
              leading: (color) =>
                  AppIcon(destination.icon, size: 24, color: color),
              page: destination.pageBuilder,
            ),
            // The rail has no place for it.
            if (store && destination.id == _Page.extensions)
              (
                id: 'store',
                title: l10n.navStore,
                leading: (color) =>
                    AppIcon(Icons.store_outlined, size: 24, color: color),
                page: () => const RepoTab(),
              ),
          ],
      ],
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

  /// Desktop Settings: categories on the leading side and the selected page
  /// beside them, whose own links open inside the detail pane, as in the
  /// System Settings sidebar.
  Widget _buildListDetail(BuildContext context) {
    return MornyeSettingsTheme(
      child: Builder(
        builder: (context) {
          final theme = Theme.of(context);
          const listWidth = 260.0;
          final rtl = Directionality.of(context) == TextDirection.rtl;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The page beside the list keeps it clear of the window
              // buttons, except in a right-to-left language.
              DesktopWindowButtonRoom.pane(
                context,
                rightInset: rtl ? 0 : desktopMaterialContentMaxWidth,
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
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: MornyeTheme.metadataDividerColor(context),
              ),
              Expanded(
                child: ClipRect(
                  child: Builder(
                    builder: (context) {
                      final detailChild = Semantics(
                        container: true,
                        child: HeroControllerScope.none(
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
                      );
                      return LayoutBuilder(
                        builder: (context, constraints) {
                          final mediaQuery = MediaQuery.of(context);
                          // The page fills the pane up to a column width and
                          // is centered beyond that.
                          final width = MornyeSettingsTheme.desktopList(context)
                              ? min(
                                  constraints.maxWidth,
                                  MornyeSettingsTheme.desktopColumnWidth,
                                )
                              : constraints.maxWidth;
                          final beside = constraints.maxWidth - width;
                          // Pages measure the detail pane, not the window.
                          return Align(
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
                                      (rtl ? listWidth : 0) + beside / 2,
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

  /// A tablet's sheet: the categories stay beside the open page, whose own
  /// links open next to them.
  Widget _buildSheetPanes(BuildContext context) {
    _detailScroll ??= MornyePageSheetScope.maybeOf(
      context,
    )!.newScrollController();
    return MornyeSettingsTheme(
      child: Builder(
        builder: (context) {
          final media = MediaQuery.of(context);
          final size = media.size;
          final listWidth = (size.width * 0.34).clamp(232.0, 320.0);
          // Pages measure their pane, not the sheet.
          Widget pane({
            required bool list,
            required double width,
            required Widget child,
          }) => MediaQuery(
            data: media.copyWith(size: Size(width, size.height)),
            child: MornyePageSheetPane(list: list, child: child),
          );
          return Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    key: const ValueKey('settings-category-list'),
                    width: listWidth,
                    child: pane(
                      list: true,
                      width: listWidth,
                      child: Material(
                        type: MaterialType.transparency,
                        child: ValueListenableBuilder(
                          valueListenable: _query,
                          builder: (context, value, _) =>
                              _buildCategoryList(context, value),
                        ),
                      ),
                    ),
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 0.5,
                    color: MornyeTheme.metadataDividerColor(context),
                  ),
                  Expanded(
                    child: pane(
                      list: false,
                      width: size.width - listWidth - 1,
                      child: ClipRect(
                        child: Semantics(
                          container: true,
                          // Back closes the pages opened here first.
                          child: NavigatorPopHandler<Object?>(
                            key: ObjectKey(_detailNavigatorKey),
                            onPopWithResult: (_) =>
                                _detailNavigatorKey.currentState?.maybePop(),
                            child: HeroControllerScope.none(
                              child: Navigator(
                                key: _detailNavigatorKey,
                                onGenerateInitialRoutes: (_, _) => [
                                  PageRouteBuilder<void>(
                                    transitionDuration: Duration.zero,
                                    reverseTransitionDuration: Duration.zero,
                                    pageBuilder: (_, _, _) =>
                                        PrimaryScrollController(
                                          controller: _detailScroll!,
                                          child: _detailPage(),
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const PositionedDirectional(
                top: 0,
                end: 0,
                child: MornyePageSheetClose(),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCategoryList(BuildContext context, String value) {
    final theme = Theme.of(context);
    final sheet = MornyePageSheetPane.maybeOf(context) != null;
    final shade = theme.brightness == Brightness.dark ? 300 : 800;
    Widget symbol(IconData icon, MaterialColor color) => sheet
        ? SizedBox(
            width: 28,
            child: Center(child: AppIcon(icon, size: 22, color: color[shade])),
          )
        : _CategoryIcon(icon: icon, color: color);
    final query = SettingsSearchQuery(value);
    final groups = _groups(context);
    final destinations = [for (final group in groups) ...group.destinations];

    Widget categoryRow(_Destination destination) {
      final index = destinations.indexOf(destination);
      return _CategoryRow(
        key: ValueKey('settings-category:${destination.title}'),
        leading: symbol(destination.icon, destination.iconColor),
        title: destination.title,
        selected: index == _selected,
        onTap: () => _select(index),
      );
    }

    final children = <Widget>[
      Padding(
        padding: sheet
            ? const EdgeInsets.fromLTRB(6, 4, 6, 12)
            : const EdgeInsets.symmetric(vertical: 12),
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
            final avatar = ProfileAvatar(
              name: profile?.name ?? '',
              photoPath: profile?.photoPath,
              size: sheet
                  ? 44
                  : MornyeSettingsTheme.desktopList(context)
                  ? 28
                  : 36,
            );
            return _CategoryRow(
              key: const ValueKey('settings-category:profile'),
              // Without a photo its disc is the sheet's own color.
              leading: sheet
                  ? Theme(
                      data: theme.copyWith(
                        colorScheme: theme.colorScheme.copyWith(
                          primaryContainer: theme.colorScheme.surfaceContainer,
                        ),
                      ),
                      child: avatar,
                    )
                  : avatar,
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
        children.add(
          SizedBox(height: MornyeSettingsTheme.desktopList(context) ? 10 : 16),
        );
        children.addAll(group.destinations.map(categoryRow));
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
      for (final result in matches) {
        final entry = result.entry;
        if (entry == null) {
          children.add(categoryRow(result.destination));
          continue;
        }
        final index = destinations.indexOf(result.destination);
        children.add(
          _CategoryRow(
            key: ValueKey(
              'settings-search:${result.destination.title}:${entry.title}',
            ),
            leading: symbol(entry.icon, result.destination.iconColor),
            title: entry.title,
            subtitle: result.destination.title,
            selected: false,
            onTap: () => _select(index, target: entry.targetLabel),
          ),
        );
      }
    }

    if (sheet) {
      return CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: context.l10n.settingsTitle),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              10,
              0,
              10,
              16 + MediaQuery.paddingOf(context).bottom,
            ),
            sliver: SliverList.list(children: children),
          ),
        ],
      );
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
      Widget card(_Group group) => SettingsGroup(
        margin: margin,
        children: [
          for (var i = 0; i < group.destinations.length; i++)
            _itemFor(
              group.destinations[i],
              showDivider: i != group.destinations.length - 1,
            ),
        ],
      );

      // The short Mornye rows often fit in the viewport and its cache.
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

/// A category in the desktop settings list. The selected one has a quiet
/// gray fill, as in the System Settings sidebar.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    super.key,
    required this.leading,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;

  /// A tablet's row, as in the app's own tablet sidebar.
  Widget _touch(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(22);
    final fill = scheme.onSurface.withValues(
      alpha: scheme.brightness == Brightness.dark ? 0.12 : 0.08,
    );
    final subtitle = this.subtitle;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: radius,
        splashFactory: NoSplash.splashFactory,
        highlightColor: fill.withValues(alpha: fill.a * 0.6),
        hoverColor: Colors.transparent,
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: radius,
            color: selected ? fill : null,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  leading,
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontSize: 16,
                            height: 1.2,
                            fontWeight: selected ? FontWeight.w600 : null,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    if (MornyePageSheetPane.maybeOf(context) != null) return _touch(context);
    // A computer's row is the app sidebar's: 13 pt in a 30 pt row.
    final desktop = MornyeSettingsTheme.desktopList(context);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(8);
    final dark = colorScheme.brightness == Brightness.dark;
    final foreground = colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          // The app sidebar's quiet gray, so the colored category tiles keep
          // their own color.
          color: selected
              ? foreground.withValues(alpha: dark ? 0.12 : 0.08)
              : Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            hoverColor: foreground.withValues(alpha: 0.05),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: desktop ? 30 : 36),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  children: [
                    IconTheme.merge(
                      data: IconThemeData(color: foreground),
                      child: leading,
                    ),
                    SizedBox(width: desktop ? 8 : 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style:
                                (desktop
                                        ? textTheme.bodyLarge?.copyWith(
                                            fontSize: 13,
                                          )
                                        : textTheme.bodyMedium)
                                    ?.copyWith(
                                      color: foreground,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : null,
                                    ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              style: textTheme.bodySmall?.copyWith(
                                color: selected
                                    ? foreground.withValues(alpha: 0.8)
                                    : colorScheme.onSurfaceVariant,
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

/// A category's white symbol on a tile in its color, as in System Settings.
class _CategoryIcon extends StatelessWidget {
  const _CategoryIcon({required this.icon, required this.color});

  final IconData icon;
  final MaterialColor color;

  @override
  Widget build(BuildContext context) {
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
