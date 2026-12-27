import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/screens/network_storage_screen.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/audiobooks/audiobook_add_folder.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopHairline;
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart'
    show networkDesktopInset;
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart';

/// A server and the folders opened inside it, outermost first.
typedef AudiobookNetworkPlace = ({
  NetworkConnection connection,
  List<NetworkEntry> trail,
});

/// Picks a folder on a saved network storage server for audiobooks: first
/// the server, then its folders one level at a time. Pops with the folder
/// as an [AudiobookPickedFolder], or null when the listener goes back.
///
/// Unlike the upload folder picker of [NetworkStorageScreen], it asks for
/// no write access, so read-only servers work.
class AudiobookNetworkFolderScreen extends ConsumerStatefulWidget {
  const AudiobookNetworkFolderScreen({super.key})
    : inSheet = false,
      place = null;

  /// One level as a step of a [SheetFlow]: the servers, or the folders of
  /// [place]. It also answers with the [AudiobookNetworkPlace] to open next.
  const AudiobookNetworkFolderScreen.step({super.key, this.place})
    : inSheet = true;

  final bool inSheet;
  final AudiobookNetworkPlace? place;

  @override
  ConsumerState<AudiobookNetworkFolderScreen> createState() =>
      _AudiobookNetworkFolderScreenState();
}

class _AudiobookNetworkFolderScreenState
    extends ConsumerState<AudiobookNetworkFolderScreen> {
  List<NetworkConnection>? _connections;
  NetworkConnection? _connection;

  /// The folders opened inside [_connection], outermost first.
  final _trail = <NetworkEntry>[];
  List<NetworkEntry>? _folders;

  /// What each folder of [_connection] had, so going back up shows it.
  final _listed = <String, List<NetworkEntry>>{};
  bool _failed = false;

  /// Why the folder could not be listed, for a phone's notice.
  Object? _listError;
  int _generation = 0;

  NetworkStorageService get _service =>
      ref.read(audiobookNetworkStorageProvider);

  String get _path => _trail.isEmpty ? '' : _trail.last.path;

  @override
  void initState() {
    super.initState();
    if (widget.place case final place?) {
      _connection = place.connection;
      _trail.addAll(place.trail);
      _list();
    } else {
      _loadConnections();
    }
  }

  Future<void> _loadConnections() async {
    final generation = ++_generation;
    setState(() {
      // Known ones stay while they are read again.
      _connections = _failed ? null : _service.knownConnections;
      _failed = false;
    });
    try {
      final connections = await _service.connections();
      if (!mounted || generation != _generation) return;
      setState(() => _connections = connections);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _connections = const [];
        _failed = true;
      });
    }
  }

  Future<void> _list() async {
    final connection = _connection;
    if (connection == null) return;
    final generation = ++_generation;
    final path = _path;
    setState(() {
      _folders = _listed[path];
      _failed = false;
    });
    try {
      final entries = await _service.list(connection, path);
      if (!mounted || generation != _generation) return;
      final folders = [
        for (final entry in entries)
          if (entry.directory) entry,
      ];
      setState(() {
        _folders = _listed[path] = folders;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _folders = const [];
        _failed = true;
        _listError = error;
      });
    }
  }

  void _open(NetworkConnection connection, List<NetworkEntry> trail) =>
      SheetFlow.answer(context, (connection: connection, trail: trail));

  void _openConnection(NetworkConnection connection) {
    if (widget.inSheet) return _open(connection, const []);
    _connection = connection;
    _trail.clear();
    _listed.clear();
    _list();
  }

  void _enter(NetworkEntry folder) {
    if (widget.inSheet) return _open(_connection!, [..._trail, folder]);
    _trail.add(folder);
    _list();
  }

  /// One level up; from the server list, back to where the picker opened.
  void _up() {
    if (_trail.isNotEmpty) {
      _trail.removeLast();
      _list();
    } else if (_connection != null) {
      _generation++;
      setState(() {
        _connection = null;
        _folders = null;
        _failed = false;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  void _use() {
    final connection = _connection;
    if (connection == null) return;
    final AudiobookPickedFolder picked = (
      kind: AudiobookFolderKind.network,
      location: NetworkStorageService.source(connection.id, _path),
      name: _trail.isEmpty ? connection.name : _trail.last.name,
      bookmark: null,
    );
    SheetFlow.answer(context, picked);
  }

  Future<void> _openNetworkStorage() async {
    await openSettingsPart(
      context,
      SettingsPart.network,
      page: (_) => const NetworkStorageScreen(),
    );
    if (mounted) await _loadConnections();
  }

  @override
  Widget build(BuildContext context) {
    final connection = _connection;
    final title = _trail.isNotEmpty
        ? _trail.last.name
        : connection?.name ?? context.l10n.networkStorage;
    if (widget.inSheet) return _sheetPage(context, title, connection);
    if (_desktop(context)) {
      // A computer lists servers and folders as plain rows on the window.
      return PopScope(
        canPop: connection == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _up();
        },
        child: Scaffold(
          body: CustomScrollView(
            slivers: [
              AppSliverHeader.page(title: title, onBack: _up),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  networkDesktopInset,
                  8,
                  networkDesktopInset,
                  32,
                ),
                sliver: SliverMainAxisGroup(
                  slivers: connection == null
                      ? _connectionSlivers(context)
                      : _folderSlivers(context, connection),
                ),
              ),
              const NavBarSliverSpacer(),
            ],
          ),
        ),
      );
    }
    return PopScope(
      canPop: connection == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _up();
      },
      child: MornyeSettingsTheme(
        child: Scaffold(
          body: CustomScrollView(
            slivers: [
              AppSliverHeader.page(title: title, onBack: _up),
              WideListSliverPadding(
                sliver: SliverMainAxisGroup(slivers: _slivers(connection)),
              ),
              const NavBarSliverSpacer(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _slivers(NetworkConnection? connection) => connection == null
      ? fadeLoadedState(
          context,
          _connectionSlivers(context),
          loading: _connections == null,
          key: const ValueKey('audiobook-connections-state'),
          delayLoading: true,
        )
      : _folderSlivers(context, connection);

  Widget _sheetPage(
    BuildContext context,
    String title,
    NetworkConnection? connection,
  ) => AppScrollableSheet(
    builder: (context, controller) => AppBottomSheet(
      title: title,
      child: CustomScrollView(
        controller: controller,
        shrinkWrap: true,
        slivers: [
          ..._slivers(connection),
          SliverToBoxAdapter(child: SizedBox(height: context.tokens.gapLg)),
        ],
      ),
    ),
  );

  List<Widget> _connectionSlivers(BuildContext context) {
    final connections = _connections;
    if (connections == null) {
      return const [SliverToBoxAdapter(child: _RowsSkeleton())];
    }
    if (_failed) {
      return [
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.error_outline,
            title: context.l10n.audiobookNetworkServersFailed,
            action: ExpressiveButton(
              text: true,
              icon: const Icon(Icons.refresh),
              onPressed: _loadConnections,
              child: Text(context.l10n.dialogRetry),
            ),
          ),
        ),
      ];
    }
    if (connections.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.cloud_outlined,
            title: context.l10n.audiobookNetworkNoConnectionsTitle,
            message: context.l10n.audiobookNetworkNoConnectionsMessage,
            action: ExpressiveButton(
              tonal: true,
              onPressed: _openNetworkStorage,
              child: Text(context.l10n.audiobookNetworkOpen),
            ),
          ),
        ),
      ];
    }
    if (_desktop(context)) {
      return [
        SliverList.builder(
          itemCount: connections.length,
          itemBuilder: (context, index) => DesktopPlainRow(
            key: ValueKey('audiobook-server:${connections[index].id}'),
            icon: CupertinoIcons.cloud,
            title: connections[index].name,
            subtitle: connections[index].root.host,
            trailing: const _DesktopChevron(),
            rule: index < connections.length - 1,
            onTap: () => _openConnection(connections[index]),
          ),
        ),
      ];
    }
    return [
      SliverToBoxAdapter(
        child: SettingsGroup(
          children: [
            for (final (index, connection) in connections.indexed)
              SettingsItem(
                key: ValueKey('audiobook-server:${connection.id}'),
                icon: Icons.cloud_outlined,
                showIconInMornye: true,
                title: connection.name,
                subtitle: connection.root.host,
                showDivider: index < connections.length - 1,
                onTap: () => _openConnection(connection),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _folderSlivers(
    BuildContext context,
    NetworkConnection connection,
  ) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final folders = _folders;
    if (_desktop(context)) {
      final theme = Theme.of(context);
      final gray = theme.colorScheme.onSurfaceVariant;
      return [
        // The place in gray beside the one accent capsule, over a hairline.
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${connection.root.host}/${_path.replaceAll(RegExp(r'/+$'), '')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      height: 15 / 12,
                      color: gray,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                DesktopPushButton(
                  label: context.l10n.audiobookNetworkUseFolder,
                  accent: true,
                  onPressed: _failed || folders == null ? null : _use,
                ),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(child: DesktopHairline()),
        if (folders == null)
          const SliverToBoxAdapter(child: _RowsSkeleton())
        else if (_failed)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: Icons.error_outline,
              title: context.l10n.audiobookNetworkLoadFailed,
              action: ExpressiveButton(
                text: true,
                onPressed: _list,
                child: Text(context.l10n.dialogRetry),
              ),
            ),
          )
        else if (folders.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                context.l10n.audiobookNetworkNoFolders,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  color: gray,
                ),
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: folders.length,
            itemBuilder: (context, index) => DesktopPlainRow(
              key: ValueKey('audiobook-network-folder:${folders[index].path}'),
              icon: CupertinoIcons.folder,
              title: folders[index].name,
              trailing: const _DesktopChevron(),
              rule: index < folders.length - 1,
              onTap: () => _enter(folders[index]),
            ),
          ),
      ];
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.gapLg + 8,
            tokens.gapXs,
            tokens.gapLg + 8,
            tokens.gapLg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${connection.root.host}/${_path.replaceAll(RegExp(r'/+$'), '')}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: tokens.gapMd),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: widget.inSheet ? double.infinity : 480,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: ExpressiveButton(
                      onPressed: _failed || folders == null ? null : _use,
                      icon: const AppIcon.adaptive(Icons.check),
                      child: Text(context.l10n.audiobookNetworkUseFolder),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ...fadeLoadedState(
        context,
        loading: folders == null,
        key: const ValueKey('audiobook-folders-state'),
        delayLoading: true,
        [
          if (folders == null)
            const SliverToBoxAdapter(child: _RowsSkeleton())
          else if (_failed && materialRefreshedLayout(context))
            // The refreshed look says why, such as a refused sign-in, with Retry.
            SliverToBoxAdapter(
              child: EmptyState(
                icon: Icons.cloud_off_outlined,
                title: context.l10n.audiobookNetworkLoadFailed,
                message: _listError == null
                    ? null
                    : networkStorageErrorMessage(
                        context,
                        _listError!,
                        protocol: _connection?.protocol,
                      ),
                action: ExpressiveButton(
                  tonal: true,
                  icon: const Icon(Icons.refresh),
                  onPressed: _list,
                  child: Text(context.l10n.dialogRetry),
                ),
              ),
            )
          else if (_failed)
            SliverToBoxAdapter(
              child: EmptyState(
                icon: Icons.error_outline,
                title: context.l10n.audiobookNetworkLoadFailed,
                action: ExpressiveButton(
                  text: true,
                  icon: const Icon(Icons.refresh),
                  onPressed: _list,
                  child: Text(context.l10n.dialogRetry),
                ),
              ),
            )
          else if (folders.isEmpty && materialRefreshedLayout(context))
            SliverToBoxAdapter(
              child: EmptyState(
                icon: Icons.folder_open_outlined,
                title: context.l10n.audiobookNetworkNoFolders,
              ),
            )
          else if (folders.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(tokens.gapXl),
                child: Text(
                  context.l10n.audiobookNetworkNoFolders,
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            SliverToBoxAdapter(
              child: SettingsGroup(
                children: [
                  for (final (index, folder) in folders.indexed)
                    SettingsItem(
                      key: ValueKey('audiobook-network-folder:${folder.path}'),
                      icon: Icons.folder_outlined,
                      title: folder.name,
                      showDivider: index < folders.length - 1,
                      onTap: () => _enter(folder),
                    ),
                ],
              ),
            ),
        ],
      ),
    ];
  }
}

bool _desktop(BuildContext context) => context.isMornye && isDesktopPlatform;

/// The small gray chevron at the end of a row that opens a folder.
class _DesktopChevron extends StatelessWidget {
  const _DesktopChevron();

  @override
  Widget build(BuildContext context) => Icon(
    CupertinoIcons.chevron_forward,
    size: 13,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

/// Settings rows while a list loads: an icon and a line each.
class _RowsSkeleton extends StatelessWidget {
  const _RowsSkeleton();

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return ExcludeSemantics(
      child: ShimmerLoading(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
          child: Column(
            children: [
              for (var index = 0; index < 4; index++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      const SkeletonBox(width: 24, height: 24, borderRadius: 6),
                      const SizedBox(width: 16),
                      SkeletonBox(
                        width: 120.0 + (index % 3) * 40,
                        height: scaler.scale(14),
                        borderRadius: 4,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
