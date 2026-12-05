import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/profile_overview_provider.dart'
    show profileTraitsProvider;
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
import 'package:mornye/screens/settings/telegram_sync_page.dart';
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
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/mornye_page_sheet.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/profile_avatar.dart';

/// Whether Link is set up on this device: a device is paired, or this one
/// is shared. With an external player the Link page is listed only then.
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
  telegramSync,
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
  const _Destination({
    required this.id,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.pageBuilder,
    this.keywords = const [],
    this.searchEntries = const [],
    this.showDonationProgress = false,
    this.beta = false,
  });

  final _Page id;
  final IconData icon;
  final MaterialColor iconColor;
  final String title;
  final String subtitle;
  final Widget Function() pageBuilder;
  final bool showDonationProgress;

  /// Marks the entry with a Beta tag in the phone list. The desktop category
  /// column is too narrow for it, so those pages show the tag themselves.
  final bool beta;

  /// Extra search terms for things the title does not spell out (e.g. "SAF"
  /// for the Files page), so a user can find a page by what it does.
  final List<String> keywords;
  final List<SettingsSearchEntry> searchEntries;

  bool matches(SettingsSearchQuery query) {
    return query.matches([title, subtitle, ...keywords]);
  }
}

class _SearchResult {
  const _SearchResult(this.destination, [this.entry]);

  final _Destination destination;
  final SettingsSearchEntry? entry;
}

/// Destinations that stay visually connected inside one settings card.
class _Group {
  const _Group({required this.destinations});

  final List<_Destination> destinations;
}

/// Opens Settings as a page sheet, as Mornye phones and tablets show it.
Future<void> showSettingsSheet(
  BuildContext context, {
  AppRemoteConfigService? remoteConfigService,
}) => showMornyePageSheet<void>(
  context: context,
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
  List<_Group>? _cachedGroups;
  String _query = '';
  bool _hasRequestedDonationGoal = false;
  MonthlyDonationGoal? _monthlyGoal;
  String? _activeDonationJson;
  late final AppRemoteConfigService _remoteConfigService =
      widget.remoteConfigService ?? AppRemoteConfigService();

  /// Desktop list-detail: the selected category ([_profileSelection] for the
  /// profile), the setting a search result points at, and the detail pane's
  /// navigator. Each selection gets a fresh navigator, so the pages pushed
  /// for the previous category close. Opens on the first page after the
  /// donation card: Appearance, or Download with an external player.
  int _selected = 1;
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

  bool get _supportsListDetail => isDesktopPlatform && !widget.asPage;

  @override
  void initState() {
    super.initState();
    if (_supportsListDetail) {
      ShellNavigationService.registerSettingsDetailNavigator(
        owner: this,
        navigator: () => _detailNavigatorKey.currentState,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasRequestedDonationGoal) return;
    _hasRequestedDonationGoal = true;
    unawaited(_loadDonationGoal());
  }

  Future<void> _loadDonationGoal({bool refresh = true}) async {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final cached = await _remoteConfigService.readCachedConfig();
    if (!mounted) return;
    if (cached != null) _applyDonationGoal(cached);
    if (!refresh) return;
    final refreshed = await _remoteConfigService.fetchConfigSnapshot(
      locale: locale,
    );
    if (!mounted || refreshed == null) return;
    _applyDonationGoal(refreshed);
  }

  void _applyDonationGoal(RemoteConfigSnapshot snapshot) {
    if (_activeDonationJson == snapshot.rawJson) return;
    setState(() {
      _activeDonationJson = snapshot.rawJson;
      _monthlyGoal = snapshot.config.donate.monthlyGoal;
    });
  }

  @override
  void dispose() {
    ShellNavigationService.unregisterSettingsDetailNavigator(this);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  /// Related destinations share one card; whitespace separates each group
  /// without adding section labels that compete with the page title.
  List<_Group> _groups(BuildContext context) {
    final l10n = context.l10n;
    final settings = ref.read(settingsProvider);
    final builtInPlayer = settings.usesBuiltInPlayer;
    // A download-focused app lists Link only once it is set up.
    final linkListed = builtInPlayer || ref.read(settingsLinkInUseProvider);
    if (identical(_cachedLocalizations, l10n) &&
        _cachedBuiltInPlayer == builtInPlayer &&
        _cachedShowsRadioTab == settings.showsRadioTab &&
        _cachedLinkListed == linkListed &&
        _cachedGroups != null) {
      return _cachedGroups!;
    }

    final searchCatalog = SettingsSearchCatalog(
      l10n,
      androidAudio: Platform.isAndroid,
      builtInPlayer: builtInPlayer,
      showsRadioTab: settings.showsRadioTab,
    );
    final donate = _Destination(
      id: _Page.donate,
      icon: Icons.favorite_outline,
      iconColor: Colors.pink,
      title: l10n.settingsDonate,
      subtitle: l10n.settingsDonateSubtitle,
      keywords: const ['support', 'ko-fi', 'sponsor'],
      pageBuilder: () => DonatePage(remoteConfigService: _remoteConfigService),
      showDonationProgress: true,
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
      searchEntries: searchCatalog.appearance,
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
      keywords: const ['player', 'audio', 'playback', 'pemutaran'],
      searchEntries: searchCatalog.playback,
      pageBuilder: () => const PlaybackSettingsPage(),
    );
    final lyrics = _Destination(
      id: _Page.lyrics,
      icon: Icons.lyrics_outlined,
      iconColor: Colors.cyan,
      title: l10n.settingsLyrics,
      subtitle: l10n.settingsLyricsSubtitle,
      keywords: const ['lrc', 'synced', 'provider'],
      searchEntries: searchCatalog.lyrics,
      pageBuilder: () => const LyricsSettingsPage(),
    );
    final spoken = _Destination(
      id: _Page.spoken,
      icon: Icons.podcasts,
      iconColor: Colors.deepOrange,
      title: l10n.settingsSpokenSection,
      subtitle: l10n.settingsSpokenSubtitle,
      keywords: const ['podcast', 'audiobook', 'episode', 'radio'],
      searchEntries: searchCatalog.spoken,
      pageBuilder: () => const PodcastsSettingsPage(),
    );
    final library = _Destination(
      id: _Page.library,
      icon: Icons.library_music_outlined,
      iconColor: Colors.blue,
      title: l10n.settingsLocalLibrary,
      subtitle: l10n.settingsLocalLibrarySubtitle,
      keywords: const ['scan', 'local', 'duplicate'],
      searchEntries: searchCatalog.library,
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
    final telegramSync = _Destination(
      id: _Page.telegramSync,
      icon: Icons.cloud_sync_outlined,
      iconColor: Colors.lightBlue,
      title: l10n.telegramSyncTitle,
      subtitle: l10n.telegramSyncSubtitle,
      keywords: const ['telegram', 'backup', 'cloud', 'sync', 'restore'],
      pageBuilder: () => const TelegramSyncPage(),
    );
    final link = linkListed && (Platform.isAndroid || Platform.isIOS)
        ? _Destination(
            id: _Page.link,
            icon: Icons.devices,
            iconColor: Colors.deepPurple,
            title: l10n.linkSettingsTitle,
            subtitle: l10n.linkSettingsSubtitle,
            keywords: const [
              'computer',
              'desktop',
              'pc',
              'mac',
              'phone',
              'device',
              'pair',
              'link',
              'komputer',
              'ponsel',
              'perangkat',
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
              'ponsel',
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
      searchEntries: searchCatalog.download,
      pageBuilder: () => const DownloadSettingsPage(),
    );
    final extensions = _Destination(
      id: _Page.extensions,
      icon: Icons.extension_outlined,
      iconColor: Colors.teal,
      title: l10n.settingsExtensions,
      subtitle: l10n.settingsExtensionsSubtitle,
      keywords: const ['plugin', 'provider', 'priority', 'store'],
      searchEntries: searchCatalog.extensions,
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
      searchEntries: searchCatalog.files,
      pageBuilder: () => const FilesSettingsPage(),
    );
    final metadata = _Destination(
      id: _Page.metadata,
      icon: Icons.sell_outlined,
      iconColor: Colors.amber,
      title: l10n.settingsMetadata,
      subtitle: l10n.settingsMetadataSubtitle,
      keywords: const ['tag', 'cover', 'artwork', 'isrc', 'provider'],
      searchEntries: searchCatalog.metadata,
      pageBuilder: () => const MetadataSettingsPage(),
    );
    final app = _Destination(
      id: _Page.app,
      icon: Icons.tune_outlined,
      iconColor: Colors.blueGrey,
      title: l10n.settingsApp,
      subtitle: l10n.settingsAppSubtitle,
      keywords: const ['update', 'channel', 'debug', 'logging'],
      searchEntries: searchCatalog.app,
      pageBuilder: () => const AppSettingsPage(),
    );
    final keyboard = isDesktopPlatform
        ? _Destination(
            id: _Page.keyboard,
            icon: Icons.keyboard_outlined,
            iconColor: Colors.blueGrey,
            title: l10n.settingsKeyboardShortcuts,
            subtitle: l10n.settingsKeyboardShortcutsSubtitle,
            keywords: const ['hotkey', 'keys', 'keybinding', 'pintasan'],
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
      searchEntries: searchCatalog.cache,
      pageBuilder: () => const CacheManagementPage(),
    );
    final backup = _Destination(
      id: _Page.backup,
      icon: Icons.settings_backup_restore,
      iconColor: Colors.teal,
      title: l10n.settingsBackup,
      subtitle: l10n.settingsBackupSubtitle,
      keywords: const ['export', 'import', 'restore', 'json'],
      searchEntries: searchCatalog.backup,
      pageBuilder: () => const BackupRestorePage(),
    );
    final logs = _Destination(
      id: _Page.logs,
      icon: Icons.article_outlined,
      iconColor: Colors.brown,
      title: l10n.logTitle,
      subtitle: l10n.settingsLogsSubtitle,
      keywords: const ['debug', 'error', 'report'],
      searchEntries: searchCatalog.logs,
      pageBuilder: () => const LogScreen(),
    );
    final about = _Destination(
      id: _Page.about,
      icon: Icons.info_outline,
      iconColor: Colors.grey,
      title: l10n.settingsAbout,
      subtitle: '${l10n.aboutVersion} ${AppInfo.displayVersion}',
      keywords: const ['version', 'license', 'contributor'],
      searchEntries: searchCatalog.about,
      pageBuilder: () => const AboutPage(),
    );
    final sources = _Group(
      destinations: [
        library,
        networkStorage,
        telegramSync,
        ?link,
        ?linkDesktop,
      ],
    );
    final groups = [
      // On its own at the top, so its progress reads as the app's status.
      _Group(destinations: [donate]),
      if (builtInPlayer) ...[
        _Group(destinations: [appearance, playback, lyrics, spoken]),
        sources,
        _Group(destinations: [download, extensions, files, metadata]),
      ] else ...[
        // Download focus: what shapes a download leads the list.
        _Group(destinations: [download, files, metadata, lyrics, extensions]),
        sources,
        _Group(destinations: [appearance, playback]),
      ],
      _Group(destinations: [app, ?keyboard, cache, backup]),
      _Group(destinations: [logs, about]),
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
    await Navigator.of(
      context,
    ).push(slidePageRoute<void>(page: MornyeSettingsTheme(child: destination)));
    if (!mounted) return;

    if (page is DonatePage) {
      unawaited(_loadDonationGoal(refresh: false));
    }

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
    final goal = _monthlyGoal;
    return SettingsItem(
      icon: destination.icon,
      iconColor: _iconColorFor(destination),
      showIconInMornye: true,
      title: destination.title,
      titleTrailing: destination.beta ? const BetaBadge() : null,
      subtitle: context.isMornye ? null : destination.subtitle,
      footer: destination.showDonationProgress && goal?.isVisible == true
          ? _DonationGoalProgress(goal: goal!)
          : null,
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

  /// Content pane width from which desktop Settings shows its categories
  /// beside the selected page.
  static const double listDetailMinWidth = 720;

  @override
  Widget build(BuildContext context) {
    // The list and its search leave out built-in player settings while
    // another app plays the music.
    final builtInPlayer = ref.watch(
      settingsProvider.select((s) => s.usesBuiltInPlayer),
    );
    ref.watch(settingsProvider.select((s) => s.showsRadioTab));
    if (!builtInPlayer) ref.watch(settingsLinkInUseProvider);
    // Settings keeps the desktop scrollbar: without a wheel, a mouse has no
    // other way to reach the lower categories and rows.
    if (!_supportsListDetail) return _buildList(context);
    Widget? wide;
    bool? wideMornye;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= listDetailMinWidth) {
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

  /// The Mornye band's tabs: the profile, then every category.
  List<_BandTab> _bandTabs(BuildContext context) {
    final profile = ref.watch(userProfileProvider).value;
    final destinations = [
      for (final group in _groups(context)) ...group.destinations,
    ];
    return [
      _BandTab(
        key: 'profile',
        label: profile?.name.isNotEmpty == true
            ? profile!.name
            : context.l10n.profileTitle,
        // Without a photo the tab takes a glyph like the others; a dark
        // initials disc was all but lost on the band.
        icon: (color) => profile?.photoPath?.isNotEmpty == true
            ? ProfileAvatar(
                name: profile!.name,
                photoPath: profile.photoPath,
                size: 22,
              )
            : AppIcon(
                CupertinoIcons.person_crop_circle,
                size: 22,
                color: color,
              ),
        selected: _selected == _profileSelection,
        onTap: profile == null ? null : () => _select(_profileSelection),
      ),
      for (final (index, destination) in destinations.indexed)
        _BandTab(
          key: destination.title,
          label: destination.title,
          icon: (color) =>
              AppIcon.adaptive(destination.icon, size: 22, color: color),
          selected: index == _selected,
          onTap: () => _select(index),
        ),
    ];
  }

  /// The search results that replace the form while the field has text.
  Widget _bandSearchResults(BuildContext context) {
    final query = SettingsSearchQuery(_query);
    final destinations = [
      for (final group in _groups(context)) ...group.destinations,
    ];
    final matches = <_SearchResult>[
      for (final destination in destinations) ...[
        if (destination.matches(query)) _SearchResult(destination),
        for (final entry in destination.searchEntries)
          if (entry.matches(query)) _SearchResult(destination, entry),
      ],
    ];
    void open(_SearchResult result) {
      _searchController.clear();
      setState(() => _query = '');
      _select(
        destinations.indexOf(result.destination),
        target: result.entry?.targetLabel,
      );
    }

    return _BandSearchResults(
      emptyText: context.l10n.settingsSearchNoResults(_query.trim()),
      results: [
        for (final result in matches)
          (
            key: result.entry == null
                ? 'settings-search:${result.destination.title}'
                : 'settings-search:${result.destination.title}:'
                      '${result.entry!.title}',
            icon: result.entry?.icon ?? result.destination.icon,
            title: result.entry?.title ?? result.destination.title,
            place: result.entry == null ? null : result.destination.title,
            onTap: () => open(result),
          ),
      ],
    );
  }

  /// Mornye desktop Settings, as the reference app's Settings window: the
  /// categories as toolbar tabs over the selected page, set as a form.
  Widget _buildBandLayout(BuildContext context, Widget detail) {
    final tabs = _bandTabs(context);
    final unlisted = _unlisted;
    final title = _selected == _unlistedSelection && unlisted != null
        ? unlisted.title
        : tabs.where((tab) => tab.selected).firstOrNull?.label ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsTabBand(
          key: const ValueKey('settings-category-list'),
          title: title,
          tabs: tabs,
          search: AppSearchField(
            controller: _searchController,
            focusNode: _searchFocusNode,
            compact: true,
            hintText: context.l10n.settingsSearchHint,
            clearTooltip: context.l10n.dialogClear,
            samplesBackdrop: false,
            onChanged: (value) => setState(() => _query = value),
            onClear: () => setState(() => _query = ''),
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              detail,
              if (!SettingsSearchQuery(_query).isEmpty)
                ColoredBox(
                  color: Theme.of(context).colorScheme.surface,
                  child: _bandSearchResults(context),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Desktop Settings: categories on the leading side and the selected page
  /// beside them, whose own links open inside the detail pane. Material
  /// follows the M3 list-detail layout; Mornye follows the reference app's
  /// Settings window, with the categories as tabs above the page.
  Widget _buildListDetail(BuildContext context) {
    final mornye = context.isMornye;
    // Mornye's band and form keep the window's plain background.
    return Builder(
      builder: (context) {
        final theme = Theme.of(context);
        final detail = ClipRect(
          child: Builder(
            builder: (context) {
              final detailPane = _detailFade(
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
              );
              // Mornye sets the pages as the reference app's
              // Settings window form.
              final detailChild = Semantics(
                container: true,
                child: mornye
                    ? MornyeSettingsForm(child: detailPane)
                    : detailPane,
              );
              return LayoutBuilder(
                builder: (context, constraints) {
                  final mediaQuery = MediaQuery.of(context);
                  // Pages measure the detail pane, not the window.
                  return MediaQuery(
                    data: mediaQuery.copyWith(
                      size: Size(constraints.maxWidth, constraints.maxHeight),
                    ),
                    // A semantics container keeps the detail routes'
                    // modal barriers from hiding the category list.
                    child: detailChild,
                  );
                },
              );
            },
          ),
        );
        if (mornye) return _buildBandLayout(context, detail);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              key: const ValueKey('settings-category-list'),
              width: 320,
              child: Material(
                color: theme.colorScheme.surfaceContainerLow,
                child: _buildCategoryList(context),
              ),
            ),
            Expanded(child: detail),
          ],
        );
      },
    );
  }

  /// Material's category sidebar.
  Widget _buildCategoryList(BuildContext context) {
    final theme = Theme.of(context);
    final query = SettingsSearchQuery(_query);
    final groups = _groups(context);
    final destinations = [for (final group in groups) ...group.destinations];
    final goal = _monthlyGoal;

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
          selected: index == _selected,
        ),
        title: destination.title,
        footer: destination.showDonationProgress && goal?.isVisible == true
            ? _DonationGoalProgress(goal: goal!)
            : null,
        selected: index == _selected,
        onTap: () => _select(index),
      );
    }

    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
        child: Semantics(
          header: true,
          child: Text(
            context.l10n.settingsTitle,
            style: theme.textTheme.headlineSmall,
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppSearchField(
          controller: _searchController,
          focusNode: _searchFocusNode,
          hintText: context.l10n.settingsSearchHint,
          clearTooltip: context.l10n.dialogClear,
          samplesBackdrop: false,
          onChanged: (value) => setState(() => _query = value),
          onClear: () => setState(() => _query = ''),
        ),
      ),
      Consumer(
        builder: (context, ref, _) {
          final profile = ref.watch(userProfileProvider).value;
          final named = profile?.name.isNotEmpty == true;
          final traits = profileTraitLine(
            context,
            ref.watch(profileTraitsProvider).value ?? const [],
          );
          return _CategoryRow(
            key: const ValueKey('settings-category:profile'),
            leading: ProfileAvatar(
              name: profile?.name ?? '',
              photoPath: profile?.photoPath,
              size: 40,
            ),
            title: named ? profile!.name : context.l10n.profileSetUp,
            subtitle: traits ?? context.l10n.profileEdit,
            selected: _selected == _profileSelection,
            onTap: profile == null ? null : () => _select(_profileSelection),
          );
        },
      ),
    ];

    if (query.isEmpty) {
      for (final group in groups) {
        children.add(const SizedBox(height: 12));
        final last = group.destinations.length - 1;
        for (final (index, destination) in group.destinations.indexed) {
          children.add(
            categoryRow(destination, first: index == 0, last: index == last),
          );
        }
      }
    } else {
      final matches = <_SearchResult>[
        for (final destination in destinations) ...[
          if (destination.matches(query)) _SearchResult(destination),
          for (final entry in destination.searchEntries)
            if (entry.matches(query)) _SearchResult(destination, entry),
        ],
      ];
      children.add(const SizedBox(height: 12));
      if (matches.isEmpty) {
        children.add(
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              context.l10n.settingsSearchNoResults(_query.trim()),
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
            leading: _CategoryIcon(icon: entry.icon, selected: false),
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

  Widget _buildList(BuildContext context) {
    final tokens = context.tokens;
    final wideInset = wideListInset(context);
    final query = SettingsSearchQuery(_query);
    final groups = _groups(context);

    final margin = EdgeInsets.fromLTRB(
      tokens.gapLg + wideInset,
      context.isMornye ? 12 : tokens.gapSm,
      tokens.gapLg + wideInset,
      context.isMornye ? 12 : tokens.gapSm,
    );

    final List<Widget> body;
    if (query.isEmpty) {
      body = [
        for (final group in groups)
          SliverToBoxAdapter(
            child: SettingsGroup(
              margin: margin,
              children: [
                for (var i = 0; i < group.destinations.length; i++)
                  _itemFor(
                    group.destinations[i],
                    showDivider: i != group.destinations.length - 1,
                  ),
              ],
            ),
          ),
      ];
    } else {
      final matches = <_SearchResult>[
        for (final group in groups)
          for (final destination in group.destinations) ...[
            if (destination.matches(query)) _SearchResult(destination),
            for (final entry in destination.searchEntries)
              if (entry.matches(query)) _SearchResult(destination, entry),
          ],
      ];
      body = matches.isEmpty
          ? [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(tokens.gapXl),
                  child: Text(
                    context.l10n.settingsSearchNoResults(_query.trim()),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ]
          : [
              SliverSettingsGroup(
                margin: margin,
                itemCount: matches.length,
                itemBuilder: (context, index) => _searchItemFor(
                  matches[index],
                  showDivider: index != matches.length - 1,
                ),
              ),
            ];
    }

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
                onChanged: (value) => setState(() => _query = value),
                onClear: () => setState(() => _query = ''),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Consumer(
              builder: (context, ref, _) {
                final profile = ref.watch(userProfileProvider).value;
                final traits = profileTraitLine(
                  context,
                  ref.watch(profileTraitsProvider).value ?? const [],
                );
                return SettingsGroup(
                  margin: margin,
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 16,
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
                      trailing: const AppIcon.adaptive(Icons.chevron_right),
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
          ...body,
          const NavBarSliverSpacer(),
          const SliverFillRemaining(hasScrollBody: false, child: SizedBox()),
        ],
      ),
    );
  }
}

class _DonationGoalProgress extends StatelessWidget {
  const _DonationGoalProgress({required this.goal});

  final MonthlyDonationGoal goal;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final percentage =
        '${NumberFormat('0.#', locale).format(goal.progressPercent)}%';
    return Row(
      children: [
        Expanded(
          child: AppProgressIndicator.linear(
            wavy: false,
            value: goal.progressRatio,
            minHeight: 4,
            borderRadius: BorderRadius.circular(2),
            semanticsLabel: goal.title,
            semanticsValue: goal.showPercentage ? percentage : null,
          ),
        ),
        if (goal.showPercentage) ...[
          const SizedBox(width: 8),
          // The progress bar already reads the percentage as its value.
          ExcludeSemantics(
            child: Text(
              percentage,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A category in the desktop settings list. Material lays each group out as
/// an expressive connected list, like the settings pages beside it, and
/// marks the selected row with a fully rounded `secondaryContainer` tile;
/// Mornye fills it with a quiet gray like the System Settings sidebar.
/// One tab of the Mornye Settings band.
class _BandTab {
  const _BandTab({
    required this.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String key;
  final String label;
  final Widget Function(Color color) icon;
  final bool selected;
  final VoidCallback? onTap;
}

/// The reference app's Settings toolbar, measured on 2x captures: the open
/// tab's name centered on the title line, then a row of icon tabs with the
/// open one in a raised box. Tabs that do not fit wait behind a chevron, as
/// in a native toolbar.
class _SettingsTabBand extends StatelessWidget {
  const _SettingsTabBand({
    super.key,
    required this.title,
    required this.tabs,
    required this.search,
  });

  final String title;
  final List<_BandTab> tabs;
  final Widget search;

  static const double height = 100;

  /// The title and the search field center on the window controls' line.
  static const double _titleLine = 26;
  static const double _tabTop = 44;
  static const double tabHeight = 48;
  static const double _tabMinWidth = 60;
  static const double _tabPadding = 16;
  static const double chevronWidth = 28;
  static const double _searchWidth = 180;
  static const double _sideInset = 16;

  static TextStyle labelStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium!.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 1.25,
      );

  static double _labelWidth(BuildContext context, String label, TextStyle s) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: s),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final titleStyle = Theme.of(context).textTheme.bodyMedium!.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      letterSpacing: 0,
      color: colors.onSurface.withValues(alpha: 0.85),
    );
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            colors.onSurface.withValues(alpha: 0.035),
            colors.surface,
          ),
          border: Border(
            bottom: BorderSide(
              color: colors.onSurface.withValues(alpha: 0.08),
              width: 0.5,
            ),
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              top: _titleLine - 8,
              left: _searchWidth + 2 * _sideInset,
              right: _searchWidth + 2 * _sideInset,
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                ),
              ),
            ),
            PositionedDirectional(
              top: _titleLine - AppSearchField.compactHeight / 2,
              end: _sideInset,
              width: _searchWidth,
              child: search,
            ),
            Positioned(
              top: _tabTop,
              left: _sideInset,
              right: _sideInset,
              height: tabHeight,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final style = labelStyle(context);
                  final widths = [
                    for (final tab in tabs)
                      math.max(
                        _labelWidth(context, tab.label, style) + _tabPadding,
                        _tabMinWidth,
                      ),
                  ];
                  var shown = tabs.length;
                  if (widths.fold(0.0, (sum, w) => sum + w) >
                      constraints.maxWidth) {
                    var used = chevronWidth;
                    shown = 0;
                    while (shown < tabs.length &&
                        used + widths[shown] <= constraints.maxWidth) {
                      used += widths[shown];
                      shown += 1;
                    }
                  }
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var index = 0; index < shown; index++)
                        _BandTabButton(
                          tab: tabs[index],
                          width: widths[index],
                          labelStyle: style,
                        ),
                      if (shown < tabs.length)
                        _BandOverflow(tabs: tabs.sublist(shown)),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BandTabButton extends StatefulWidget {
  const _BandTabButton({
    required this.tab,
    required this.width,
    required this.labelStyle,
  });

  final _BandTab tab;
  final double width;
  final TextStyle labelStyle;

  @override
  State<_BandTabButton> createState() => _BandTabButtonState();
}

class _BandTabButtonState extends State<_BandTabButton> {
  bool _pressed = false;

  void _press(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final tab = widget.tab;
    final onTap = tab.onTap;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final color = tab.selected
        ? colors.primary
        : colors.onSurface.withValues(alpha: _pressed ? 0.85 : 0.55);
    return KeyedSubtree(
      key: ValueKey('settings-category:${tab.key}'),
      child: Semantics(
        button: true,
        selected: tab.selected,
        enabled: onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: onTap == null ? null : (_) => _press(true),
          onTapUp: (_) => _press(false),
          onTapCancel: () => _press(false),
          onTap: onTap,
          child: SizedBox(
            width: widget.width,
            height: _SettingsTabBand.tabHeight,
            // The open tab sits in a raised box, as measured.
            child: CustomPaint(
              foregroundPainter: tab.selected ? _TabRim(dark: dark) : null,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tab.selected
                      ? colors.onSurface.withValues(alpha: dark ? 0.11 : 0.06)
                      : _pressed
                      ? colors.onSurface.withValues(alpha: 0.05)
                      : null,
                  borderRadius: BorderRadius.circular(_TabRim.radius),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(height: 24, child: Center(child: tab.icon(color))),
                    const SizedBox(height: 2),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        tab.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: widget.labelStyle.copyWith(color: color),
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

/// The open tab's 0.5 pt rim: lit along the top and bottom and dark down the
/// sides, as on 2x captures (about 96 and 90 against 14 on a 42 band).
class _TabRim extends CustomPainter {
  const _TabRim({required this.dark});

  final bool dark;

  static const double radius = 7;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.25);
    final top = Colors.white.withValues(alpha: dark ? 0.16 : 0.7);
    final bottom = Colors.white.withValues(alpha: dark ? 0.13 : 0.7);
    final shade = Colors.black.withValues(alpha: dark ? 0.8 : 0.12);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(radius - 0.25)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, shade, shade, bottom],
          stops: const [0, 0.2, 0.8, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_TabRim oldDelegate) => oldDelegate.dark != dark;
}

/// The chevron that lists the tabs a narrow window leaves out.
class _BandOverflow extends StatelessWidget {
  const _BandOverflow({required this.tabs});

  final List<_BandTab> tabs;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final anchor = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final index = await showCompactMenu<int>(
      context: context,
      anchor: anchor,
      builder: (menuContext) => CompactMenu(
        groups: [
          [
            for (final (index, tab) in tabs.indexed)
              CompactMenuItem(
                label: tab.label,
                checked: tab.selected,
                onPressed: tab.onTap == null
                    ? null
                    : () => Navigator.pop(menuContext, index),
              ),
          ],
        ],
      ),
    );
    if (index != null) tabs[index].onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).showMenuTooltip,
      child: GestureDetector(
        key: const ValueKey('settings-tab-overflow'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(context),
        child: SizedBox(
          width: _SettingsTabBand.chevronWidth,
          height: _SettingsTabBand.tabHeight,
          child: Icon(
            Icons.keyboard_double_arrow_right_rounded,
            size: 16,
            color: tabs.any((tab) => tab.selected)
                ? colors.primary
                : colors.onSurface.withValues(alpha: 0.55),
          ),
        ),
      ),
    );
  }
}

typedef _BandResult = ({
  String key,
  IconData icon,
  String title,
  String? place,
  VoidCallback onTap,
});

/// Search results in the form's column, each opening its tab.
class _BandSearchResults extends StatelessWidget {
  const _BandSearchResults({required this.results, required this.emptyText});

  final List<_BandResult> results;
  final String emptyText;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final column = settingsFormColumn(constraints.maxWidth);
      final padding = EdgeInsetsDirectional.fromSTEB(
        column.left + SettingsFormMetrics.edge - 8,
        16,
        column.right - 8,
        16,
      );
      if (results.isEmpty) {
        return Padding(
          padding: padding.add(const EdgeInsets.symmetric(horizontal: 8)),
          child: Text(
            emptyText,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        );
      }
      return ListView(
        padding: padding,
        children: [
          for (final result in results) _BandResultRow(result: result),
        ],
      );
    },
  );
}

class _BandResultRow extends StatefulWidget {
  const _BandResultRow({required this.result});

  final _BandResult result;

  @override
  State<_BandResultRow> createState() => _BandResultRowState();
}

class _BandResultRowState extends State<_BandResultRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final place = result.place;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme.bodyMedium!.copyWith(
      fontSize: 13,
      letterSpacing: 0,
      height: 1.25,
      color: colors.onSurface,
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        key: ValueKey(result.key),
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: result.onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _hovered ? colors.onSurface.withValues(alpha: 0.06) : null,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: Row(
                children: [
                  AppIcon.adaptive(
                    result.icon,
                    size: 16,
                    color: colors.onSurface.withValues(alpha: 0.55),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(result.title, style: text),
                        if (place != null)
                          Text(
                            place,
                            style: text.copyWith(
                              fontSize: 11,
                              color: colors.onSurface.withValues(alpha: 0.55),
                            ),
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
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    super.key,
    required this.leading,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.footer,
    this.first = true,
    this.last = true,
  });

  final Widget leading;
  final String title;
  final String? subtitle;

  /// Shown under the title, as the donation goal's progress is on phones.
  final Widget? footer;
  final bool selected;
  final VoidCallback? onTap;

  /// The row's place in its Material connected group.
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final radius = selected
        ? BorderRadius.circular(context.tokens.radiusCard)
        : connectedRowRadius(context, first: first, last: last);
    final foreground = selected
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurface;
    final secondary = selected
        ? foreground.withValues(alpha: 0.8)
        : colorScheme.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.only(bottom: !last ? 2 : 0),
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected
              ? colorScheme.secondaryContainer
              : settingsGroupColor(context),
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    IconTheme.merge(
                      data: IconThemeData(color: foreground),
                      child: leading,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: textTheme.labelLarge?.copyWith(
                              color: foreground,
                              fontWeight: selected ? FontWeight.w700 : null,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              style: textTheme.bodySmall?.copyWith(
                                color: secondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          if (footer != null) ...[
                            const SizedBox(height: 6),
                            footer!,
                          ],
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

/// A category glyph in Material's list-detail sidebar.
class _CategoryIcon extends StatelessWidget {
  const _CategoryIcon({required this.icon, required this.selected});

  final IconData icon;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AppIcon.adaptive(
      icon,
      size: 24,
      color: selected
          ? colorScheme.onSecondaryContainer
          : colorScheme.onSurfaceVariant,
    );
  }
}
