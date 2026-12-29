import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/smart_playlist_provider.dart';
import 'package:mornye/screens/smart_playlist_editor_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/playlist_sources.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/playlist_pocket/new_playlist_sheet.dart';
import 'package:mornye/widgets/sheet_pages.dart';

final _log = AppLogger('CreatePlaylist');

enum _PlaylistSource { empty, smart, folder, file }

/// Creates a playlist that starts empty, follows rules, holds one Library
/// folder, or imports an M3U or CSV file matched to local files.
Future<void> showCreatePlaylistSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final l10n = context.l10n;
  if (materialRefreshedLayout(context)) {
    final answer = await SheetFlow.run(
      context,
      (flow) => flow
          .step<NewPlaylistAnswer>(
            (_) => AppScrollableSheet(
              keyboardInside: true,
              builder: (_, controller) => AppBottomSheet(
                title: l10n.playlistPocketNew,
                child: NewPlaylistSheet(
                  scroll: controller,
                  onMoreFolders: _chooseFolder,
                ),
              ),
            ),
          )
          .ask(),
      dialogSize: AppDialogSize.wide,
    );
    if (answer == null || !context.mounted) return;
    if (answer.rules) {
      await openSmartPlaylistEditor(context);
    } else if (answer.message case final message?) {
      showAppSnackBar(context, content: Text(message));
    }
    return;
  }
  final sources = [
    (
      _PlaylistSource.empty,
      Icons.playlist_add,
      l10n.playlistCreateEmpty,
      l10n.playlistCreateEmptySubtitle,
    ),
    // Offered once the Library can run rules.
    if (ref.read(smartPlaylistBackendProvider) != null)
      (
        _PlaylistSource.smart,
        Icons.auto_awesome_outlined,
        l10n.smartPlaylistCreate,
        l10n.smartPlaylistCreateSubtitle,
      ),
    (
      _PlaylistSource.folder,
      Icons.folder_outlined,
      l10n.playlistCreateFromFolder,
      l10n.playlistCreateFromFolderSubtitle,
    ),
    (
      _PlaylistSource.file,
      Icons.file_open_outlined,
      l10n.playlistImportFile,
      l10n.playlistImportFileSubtitle,
    ),
  ];
  final source = await showAppScrollableBottomSheet<_PlaylistSource>(
    context: context,
    title: l10n.collectionCreatePlaylist,
    builder: (sheetContext, controller) {
      if (sheetContext.isMornye && isDesktopPlatform) {
        return _DesktopSourceList(controller: controller, sources: sources);
      }
      return SingleChildScrollView(
        controller: controller,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSheetOptions(
              children: [
                for (final (source, icon, title, subtitle) in sources)
                  AppSheetOption(
                    leading: AppIcon(icon),
                    title: Text(title),
                    subtitle: Text(subtitle),
                    onTap: () => Navigator.pop(sheetContext, source),
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      );
    },
  );
  if (source == null || !context.mounted) return;
  switch (source) {
    case _PlaylistSource.empty:
      await _createEmpty(context, ref);
    case _PlaylistSource.smart:
      await openSmartPlaylistEditor(context);
    case _PlaylistSource.folder:
      await _createFromFolder(context, ref);
    case _PlaylistSource.file:
      await importPlaylistFile(context, ref);
  }
}

Future<String?> _promptName(BuildContext context, [String? initialName]) =>
    promptPlaylistName(
      context,
      title: context.l10n.collectionCreatePlaylist,
      confirmLabel: context.l10n.actionCreate,
      initialName: initialName,
    );

Future<void> _createEmpty(BuildContext context, WidgetRef ref) async {
  final name = await _promptName(context);
  if (name == null || name.isEmpty || !context.mounted) return;
  await _guardCreate(
    context,
    () => ref.read(libraryCollectionsProvider.notifier).createPlaylist(name),
  );
}

/// Runs [create] and says so when it fails, which would otherwise end
/// without a word.
Future<T?> _guardCreate<T>(
  BuildContext context,
  Future<T> Function() create,
) async {
  final failed = context.l10n.playlistCreateFailed;
  try {
    return await create();
  } catch (error, stack) {
    _log.e('Failed to create playlist', error, stack);
    if (context.mounted) showAppSnackBar(context, content: Text(failed));
    return null;
  }
}

Future<LibraryFolder?> _pickFolder(
  BuildContext context,
  Future<List<LibraryFolder>> folders,
) => showAppScrollableBottomSheet<LibraryFolder>(
  context: context,
  title: context.l10n.playlistFolderPickerTitle,
  builder: (sheetContext, controller) =>
      _FolderList(folders: folders, controller: controller),
);

/// As [_pickFolder], over the page [context] is in.
Future<LibraryFolder?> _chooseFolder(
  BuildContext context,
  Future<List<LibraryFolder>> folders,
) => SheetFlow.choose<LibraryFolder>(
  context,
  (page) => AppScrollableSheet(
    builder: (_, controller) => AppBottomSheet(
      title: page.l10n.playlistFolderPickerTitle,
      child: _FolderList(folders: folders, controller: controller),
    ),
  ),
);

Future<void> _createFromFolder(BuildContext context, WidgetRef ref) async {
  final library = LibraryDatabase.instance;
  // The sheet may close before the scan answers; it reports any error.
  final folders = loadLibraryFolders(library)..ignore();
  final folder = await _pickFolder(context, folders);
  if (folder == null || !context.mounted) return;
  final name = await _promptName(context, folder.name);
  if (name == null || name.isEmpty || !context.mounted) return;

  final notifier = ref.read(libraryCollectionsProvider.notifier);
  final result = await _guardCreate(context, () async {
    final tracks = await libraryFolderTreeTracks(folder, library);
    final id = await notifier.createPlaylist(name);
    return notifier.linkPlaylistFolder(id, folder, tracks);
  });
  if (result == null || !context.mounted) return;
  showAppSnackBar(
    context,
    content: Text(context.l10n.playlistCreatedWithTracks(name, result)),
  );
}

/// Asks for an M3U or CSV file and makes a playlist of its songs that are in
/// the Library.
Future<void> importPlaylistFile(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final List<PlaylistImportEntry> entries;
  final String fileName;
  try {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['m3u', 'm3u8', 'csv'],
    );
    if (picked == null) return;
    fileName = picked.name;
    entries = await parsePlaylistImportFile(
      await picked.readAsBytes(),
      fileName,
    );
  } catch (e) {
    _log.e('Failed to read playlist file: $e');
    if (context.mounted) {
      showAppSnackBar(context, content: Text(l10n.playlistImportFailed));
    }
    return;
  }
  if (!context.mounted) return;
  if (entries.isEmpty) {
    showAppSnackBar(context, content: Text(l10n.playlistImportNoTracks));
    return;
  }
  final name = await _promptName(context, p.basenameWithoutExtension(fileName));
  if (name == null || name.isEmpty || !context.mounted) return;

  final notifier = ref.read(libraryCollectionsProvider.notifier);
  final imported = await _guardCreate(context, () async {
    final match = await matchPlaylistImport(entries, LibraryDatabase.instance);
    final id = await notifier.createPlaylist(name);
    final result = await notifier.addTracksToPlaylist(
      id,
      match.tracks,
      preserveOccurrences: true,
    );
    return (match, result);
  });
  if (imported == null) return;
  final (match, result) = imported;
  _log.i(
    'Imported ${result.addedCount} of ${match.tracks.length} playlist '
    'entries, ${result.alreadyInPlaylistCount} skipped as already present',
  );
  if (!context.mounted) return;
  showAppSnackBar(
    context,
    content: Text(
      l10n.playlistImportResult(result.addedCount, name, match.matched),
    ),
  );
}

/// The ways to start a playlist for Mornye on a computer: plain rows with
/// hairlines under the sheet's title, then Cancel at the bottom end.
class _DesktopSourceList extends StatelessWidget {
  const _DesktopSourceList({required this.controller, required this.sources});

  final ScrollController controller;
  final List<(_PlaylistSource, IconData, String, String)> sources;

  @override
  Widget build(BuildContext context) {
    final chevron = Icon(
      CupertinoIcons.chevron_forward,
      size: 12,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return SingleChildScrollView(
      key: const ValueKey('create-playlist-desktop'),
      controller: controller,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (source, icon, title, subtitle)) in sources.indexed)
            DesktopPlainRow(
              icon: mornyeIconFor(icon),
              title: title,
              subtitle: subtitle,
              trailing: chevron,
              rule: i < sources.length - 1,
              onTap: () => Navigator.pop(context, source),
            ),
          DesktopSheetButtons(
            children: [
              DesktopPushButton(
                label: context.l10n.dialogCancel,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FolderList extends StatefulWidget {
  const _FolderList({required this.folders, required this.controller});

  final Future<List<LibraryFolder>> folders;
  final ScrollController controller;

  @override
  State<_FolderList> createState() => _FolderListState();
}

class _FolderListState extends State<_FolderList> {
  bool _browsing = false;

  /// Why the last browse added nothing. It shows on the Browse row, as a
  /// page snackbar would be painted behind this sheet.
  String? _browseNotice;

  /// Picks any folder with the system dialog and returns it with the tracks
  /// of all its subfolders.
  Future<void> _browse() async {
    final l10n = context.l10n;
    final String? dir;
    try {
      dir = await pickDesktopDirectoryPath();
    } catch (e) {
      _log.e('Folder picker failed: $e');
      if (!mounted) return;
      setState(
        () => _browseNotice = l10n.snackbarFolderPickerFailed(
          l10n.errorMessage(e),
        ),
      );
      return;
    }
    if (dir == null || dir.isEmpty || !mounted) return;
    setState(() {
      _browsing = true;
      _browseNotice = null;
    });
    LibraryFolder? folder;
    try {
      folder = await libraryFolderTree(dir, LibraryDatabase.instance);
    } catch (e) {
      _log.e('Failed to read Library folder $dir: $e');
    }
    if (!mounted) return;
    if (folder != null && folder.ids.isNotEmpty) {
      SheetFlow.answer(context, folder);
      return;
    }
    setState(() {
      _browsing = false;
      _browseNotice = folder == null
          ? l10n.libraryFoldersLoadFailed
          : l10n.playlistBrowseFolderNoTracks;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return FutureBuilder<List<LibraryFolder>>(
      future: widget.folders,
      builder: (context, snapshot) {
        final folders = snapshot.hasError
            ? const <LibraryFolder>[]
            : snapshot.data;
        if (context.isMornye && isDesktopPlatform) {
          return _buildDesktop(context, folders);
        }
        if (folders == null) {
          // Skeleton rows in the geometry of the folder rows below.
          return SingleChildScrollView(
            controller: controller,
            child: ShimmerLoading(
              child: Column(
                children: [
                  for (var i = 0; i < 4; i++)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                      child: Row(
                        spacing: 16,
                        children: [
                          SkeletonBox(width: 24, height: 24, borderRadius: 6),
                          Expanded(
                            child: Column(
                              spacing: 6,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SkeletonBox(width: 160, height: 14),
                                SkeletonBox(width: 220, height: 12),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        }
        // Desktop can also pick any folder with the system dialog, even
        // when no Library folder is listed yet.
        final browse = isDesktopPlatform
            ? AppSheetOption(
                leading: const AppIcon(Icons.folder_open),
                title: Text(context.l10n.playlistBrowseFolder),
                subtitle: Text(
                  _browseNotice ?? context.l10n.playlistBrowseFolderSubtitle,
                ),
                trailing: _browsing
                    ? const AppLoadingIndicator(size: 24)
                    : null,
                enabled: !_browsing,
                onTap: _browse,
              )
            : null;
        if (folders.isEmpty) {
          return SingleChildScrollView(
            controller: controller,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (browse != null) AppSheetOptions(children: [browse]),
                Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: EmptyState(
                    icon: Icons.folder_outlined,
                    title: context.l10n.playlistFolderPickerEmptyTitle,
                    message: context.l10n.playlistFolderPickerEmpty,
                  ),
                ),
              ],
            ),
          );
        }
        final offset = browse == null ? 0 : 1;
        return ListView.builder(
          controller: controller,
          padding: const EdgeInsets.only(bottom: 16),
          itemCount: folders.length + offset,
          itemBuilder: (context, index) {
            Widget row(Widget option) => ConnectedGroupRow(
              index: index,
              count: folders.length + offset,
              child: option,
            );
            if (browse != null && index == 0) return row(browse);
            final folder = folders[index - offset];
            final count = context.l10n.tracksCount(folder.ids.length);
            return row(
              AppSheetOption(
                leading: const AppIcon(Icons.folder_outlined),
                title: Text(
                  folder.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  folder.path.isEmpty ? count : '$count · ${folder.path}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => SheetFlow.answer(context, folder),
              ),
            );
          },
        );
      },
    );
  }

  /// Mornye on a computer: Browse and the Library's folders as plain rows,
  /// a small spinner while they load and a gray line when there are none.
  Widget _buildDesktop(BuildContext context, List<LibraryFolder>? folders) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final rows = <Widget>[
      DesktopPlainRow(
        key: const ValueKey('create-playlist-browse'),
        icon: CupertinoIcons.folder_open,
        title: l10n.playlistBrowseFolder,
        subtitle: _browseNotice ?? l10n.playlistBrowseFolderSubtitle,
        trailing: _browsing
            ? const AppLoadingIndicator(size: 16, strokeWidth: 2)
            : null,
        rule: folders != null && folders.isNotEmpty,
        onTap: _browsing ? null : _browse,
      ),
      for (final (i, folder) in (folders ?? const <LibraryFolder>[]).indexed)
        if (l10n.tracksCount(folder.ids.length) case final count)
          DesktopPlainRow(
            icon: CupertinoIcons.folder,
            title: folder.name,
            subtitle: folder.path.isEmpty ? count : '$count · ${folder.path}',
            rule: i < folders!.length - 1,
            onTap: () => Navigator.pop(context, folder),
          ),
    ];
    return ListView(
      key: const ValueKey('create-playlist-folders-desktop'),
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      children: [
        ...rows,
        if (folders == null)
          const Padding(
            padding: EdgeInsets.all(18),
            child: Center(child: AppLoadingIndicator(size: 16, strokeWidth: 2)),
          )
        else if (folders.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Column(
              spacing: 3,
              children: [
                Text(
                  l10n.playlistFolderPickerEmptyTitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 16 / 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Text(
                  l10n.playlistFolderPickerEmpty,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    height: 14 / 11,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
