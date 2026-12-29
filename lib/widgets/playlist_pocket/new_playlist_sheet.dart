import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/playlist_sources_provider.dart';
import 'package:mornye/providers/smart_playlist_provider.dart';
import 'package:mornye/services/playlist_sources.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/playlist_pocket/new_playlist_form.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_motion.dart';

final _log = AppLogger('NewPlaylist');

/// What a [NewPlaylistSheet] closes with: a word about what was made, or that
/// it is to be made from [rules], which have a page of their own.
typedef NewPlaylistAnswer = ({bool rules, String? message});

enum _Source { empty, folder, file }

/// A new playlist for the Library: its pocket with the name on it, and what
/// it is made from. A folder or a file shows its covers in the pocket before
/// anything is made.
class NewPlaylistSheet extends ConsumerStatefulWidget {
  const NewPlaylistSheet({super.key, this.scroll, required this.onMoreFolders});

  final ScrollController? scroll;

  /// Shows every folder of the Library to pick from.
  final Future<LibraryFolder?> Function(
    BuildContext context,
    Future<List<LibraryFolder>> folders,
  )
  onMoreFolders;

  @override
  ConsumerState<NewPlaylistSheet> createState() => _NewPlaylistSheetState();
}

class _NewPlaylistSheetState extends ConsumerState<NewPlaylistSheet> {
  final _motion = PocketMotion();
  final _pocket = GlobalKey();
  final _timers = <Timer>[];

  _Source _source = _Source.empty;

  /// The source being read, with a loading sign on its tile.
  _Source? _reading;

  /// Only the last choice may still change the page.
  int _choice = 0;

  Future<List<LibraryFolder>>? _asked;
  List<LibraryFolder>? _folders;
  LibraryFolder? _folder;
  ({String name, List<Track> tracks, int matched})? _file;

  List<String> _taken = const [];
  bool _creating = false;
  String? _notice;

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _motion.dispose();
    super.dispose();
  }

  void _after(int milliseconds, VoidCallback run) => _timers.add(
    Timer(MotionPace.duration(Duration(milliseconds: milliseconds)), () {
      if (mounted) run();
    }),
  );

  /// Puts the covers of [songs] into the pocket in place of those in it.
  void _show(List<Track> songs) {
    _motion.follow(_covers(songs));
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _motion.open.target = 0;
      return _motion.settle();
    }
    _motion.open.target = songs.isEmpty ? 0 : .9;
    _motion.wake();
    // The covers stay in sight while the playlist is being named.
    if (songs.isNotEmpty) {
      final choice = _choice;
      _after(520, () {
        if (choice != _choice ||
            !MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
          return;
        }
        _motion.open.target = .5;
        _motion.wake();
      });
    }
  }

  /// Songs of different albums, as a playlist of them would look.
  static List<Track> _covers(List<Track> songs) {
    final seen = <String>{};
    final chosen = songs
        .where(
          (song) =>
              song.coverUrl != null && seen.add(song.albumName.toLowerCase()),
        )
        .take(PocketMotion.covers)
        .toList();
    return chosen.isEmpty ? songs.take(PocketMotion.covers).toList() : chosen;
  }

  void _pick(_Source source) {
    if (_creating) return;
    unawaited(HapticFeedback.selectionClick());
    switch (source) {
      case _Source.empty:
        _choice++;
        setState(() {
          _source = source;
          _reading = null;
          _notice = null;
        });
        _show(const []);
      case _Source.folder:
        unawaited(_pickFolder());
      case _Source.file:
        unawaited(_pickFile());
    }
  }

  Future<void> _pickFolder() async {
    final choice = ++_choice;
    setState(() {
      _source = _Source.folder;
      _reading = _folders == null ? _Source.folder : null;
      _notice = null;
    });
    if (_folder case final folder?) return _preview(folder);
    if (_folders == null) {
      try {
        _folders = await (_asked ??= ref
            .read(playlistSourcesProvider)
            .folders());
      } catch (error, stack) {
        _log.e('Failed to read the Library folders', error, stack);
        _asked = null;
        if (!mounted || choice != _choice) return;
        return setState(() {
          _reading = null;
          _notice = context.l10n.libraryFoldersLoadFailed;
        });
      }
      if (!mounted) return;
    }
    if (choice != _choice) return;
    final first = _near().firstOrNull;
    setState(() {
      _reading = null;
      _folder = first;
      if (first == null) _notice = context.l10n.playlistFolderPickerEmpty;
    });
    if (first == null) return _show(const []);
    unawaited(_preview(first));
  }

  /// The folders with the most songs. Those that hold the whole Library say
  /// nothing about a playlist.
  List<LibraryFolder> _near() {
    final folders = _folders ?? const <LibraryFolder>[];
    final most = folders.fold(0, (most, f) => math.max(most, f.ids.length));
    var near = [
      for (final folder in folders)
        if (folder.ids.length < most) folder,
    ];
    if (near.isEmpty) near = [...folders];
    near.sort((a, b) => b.ids.length.compareTo(a.ids.length));
    final chosen = _folder;
    near = near.take(5).toList();
    if (chosen != null && !near.any((f) => _same(f, chosen))) {
      near.insert(0, chosen);
    }
    return near;
  }

  static bool _same(LibraryFolder a, LibraryFolder b) =>
      a.sourceId == b.sourceId && a.path == b.path;

  Future<void> _preview(LibraryFolder folder) async {
    final choice = ++_choice;
    setState(() {
      _source = _Source.folder;
      _reading = null;
      _folder = folder;
      _notice = null;
    });
    // A few songs are enough for its covers.
    final some = LibraryFolder(
      name: folder.name,
      path: folder.path,
      sourceId: folder.sourceId,
      ids: folder.ids.take(60).toList(),
    );
    List<Track> songs;
    try {
      songs = await ref.read(playlistSourcesProvider).tracksOf(some);
    } catch (error, stack) {
      _log.w('No covers of ${folder.path}: $error\n$stack');
      songs = const [];
    }
    if (mounted && choice == _choice) _show(songs);
  }

  Future<void> _moreFolders() async {
    final asked = _asked ??= ref.read(playlistSourcesProvider).folders();
    final folder = await widget.onMoreFolders(context, asked);
    if (folder == null || !mounted || _creating) return;
    unawaited(_preview(folder));
  }

  Future<void> _pickFile() async {
    final l10n = context.l10n;
    final choice = ++_choice;
    setState(() {
      _reading = _Source.file;
      _notice = null;
    });
    String? notice;
    ({String name, List<Track> tracks, int matched})? file;
    try {
      final sources = ref.read(playlistSourcesProvider);
      final picked = await sources.pickFile();
      if (picked != null && picked.entries.isEmpty) {
        notice = l10n.playlistImportNoTracks;
      } else if (picked != null) {
        final (:tracks, :matched) = await sources.match(picked.entries);
        file = (name: picked.name, tracks: tracks, matched: matched);
      }
    } catch (error, stack) {
      _log.e('Failed to read a playlist file', error, stack);
      notice = l10n.playlistImportFailed;
    }
    if (!mounted || choice != _choice) return;
    // Without a file the page stays as it was.
    setState(() {
      _reading = null;
      _notice = notice;
      if (file == null) return;
      _file = file;
      _source = _Source.file;
    });
    if (file != null) _show(file.tracks);
  }

  Future<void> _create(String name) async {
    if (_creating) return;
    final l10n = context.l10n;
    final still = !MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    setState(() {
      _creating = true;
      _notice = null;
    });
    final playlists = ref.read(libraryCollectionsProvider.notifier);
    String? message;
    try {
      switch (_source) {
        case _Source.empty:
          await playlists.createPlaylist(name);
        case _Source.folder:
          final folder = _folder!;
          final songs = await ref
              .read(playlistSourcesProvider)
              .tracksOf(folder);
          final id = await playlists.createPlaylist(name);
          final count = await playlists.linkPlaylistFolder(id, folder, songs);
          message = l10n.playlistCreatedWithTracks(name, count);
        case _Source.file:
          final file = _file!;
          final id = await playlists.createPlaylist(name);
          final result = await playlists.addTracksToPlaylist(
            id,
            file.tracks,
            preserveOccurrences: true,
          );
          message = l10n.playlistImportResult(
            result.addedCount,
            name,
            file.matched,
          );
      }
    } catch (error, stack) {
      _log.e('Failed to create playlist', error, stack);
      if (!mounted) return;
      return setState(() {
        _creating = false;
        _notice = l10n.playlistCreateFailed;
      });
    }
    if (!mounted) return;
    void leave() => Navigator.of(
      context,
    ).pop<NewPlaylistAnswer>((rules: false, message: message));
    if (still) return leave();
    // The pocket closes on its songs, then goes.
    unawaited(HapticFeedback.mediumImpact());
    _motion
      ..setOpen(false)
      ..jump();
    _after(300, leave);
  }

  int get _count => switch (_source) {
    _Source.empty => 0,
    _Source.folder => _folder?.ids.length ?? 0,
    _Source.file => _file?.tracks.length ?? 0,
  };

  @override
  Widget build(BuildContext context) {
    // Its own name is not taken while the pocket closes on it.
    if (!_creating) {
      _taken = [
        for (final playlist in ref.watch(
          libraryCollectionsProvider.select((state) => state.playlists),
        ))
          playlist.name,
      ];
    }
    final given = switch (_source) {
      _Source.empty => null,
      _Source.folder => _folder?.name,
      _Source.file => _file?.name,
    };
    final ideas = playlistNameIdeas(
      context,
      given: given,
      songs: _source == _Source.file ? _file?.tracks ?? const [] : const [],
      taken: _taken,
    );
    return NewPlaylistForm(
      motion: _motion,
      pocketKey: _pocket,
      count: _count,
      ideas: ideas,
      busy: _creating,
      notice: _notice,
      onCreate: _source == _Source.folder && _folder == null ? null : _create,
      sources: _sources(context),
      choices: _source == _Source.folder ? _folderChips(context) : null,
      scroll: widget.scroll,
    );
  }

  Widget _sources(BuildContext context) {
    final l10n = context.l10n;
    Widget tile(_Source source, IconData icon, String text) => _SourceTile(
      key: ValueKey('new-playlist-${source.name}'),
      icon: icon,
      text: text,
      selected: _source == source,
      busy: _reading == source,
      onTap: () => _pick(source),
    );
    return _SourceTiles(
      children: [
        tile(_Source.empty, Icons.playlist_add, l10n.playlistSourceEmpty),
        // Offered once the Library can run rules.
        if (ref.watch(smartPlaylistBackendProvider) != null)
          _SourceTile(
            key: const ValueKey('new-playlist-rules'),
            icon: Icons.auto_awesome_outlined,
            text: l10n.playlistSourceRules,
            onTap: () => Navigator.of(
              context,
            ).pop<NewPlaylistAnswer>((rules: true, message: null)),
          ),
        tile(_Source.folder, Icons.folder_outlined, l10n.playlistSourceFolder),
        tile(_Source.file, Icons.file_open_outlined, l10n.playlistSourceFile),
      ],
    );
  }

  Widget? _folderChips(BuildContext context) {
    final folders = _folders;
    if (folders == null) return null;
    final near = _near();
    final chosen = _folder;
    // A computer can also browse to a folder that is not on the list.
    final more = isDesktopPlatform || folders.length > near.length;
    if (near.isEmpty && !more) return null;
    return PocketChipRow(
      centred: MediaQuery.sizeOf(context).width < 600,
      children: [
        for (final folder in near)
          PocketChip(
            text: _nameAmong(folder, near),
            selected: chosen != null && _same(folder, chosen),
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              unawaited(_preview(folder));
            },
          ),
        if (more)
          PocketChip(
            key: const ValueKey('new-playlist-more-folders'),
            text: context.l10n.playlistSourceMoreFolders,
            icon: Icons.folder_open,
            onTap: _moreFolders,
          ),
      ],
    );
  }

  /// Two folders of one name are told apart by the folder over them.
  static String _nameAmong(LibraryFolder folder, List<LibraryFolder> others) {
    final twins = others.where((other) => other.name == folder.name).length;
    final over = p.basename(p.dirname(folder.path));
    return twins < 2 || over.isEmpty || over == '.'
        ? folder.name
        : '$over / ${folder.name}';
  }
}

/// The sources as one block of tiles, two in a row, the last one alone where
/// they are odd.
class _SourceTiles extends StatelessWidget {
  const _SourceTiles({required this.children});

  final List<Widget> children;

  static const _gap = 2.0;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(context.tokens.radiusCard),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: _gap,
      children: [
        for (var i = 0; i < children.length; i += 2)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _gap,
              children: [
                for (final child in children.skip(i).take(2))
                  Expanded(child: child),
              ],
            ),
          ),
      ],
    ),
  );
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    super.key,
    required this.icon,
    required this.text,
    this.selected,
    this.busy = false,
    required this.onTap,
  });

  final IconData icon;
  final String text;

  /// Null for a source with a page of its own.
  final bool? selected;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chosen = selected ?? false;
    final ink = chosen ? colors.onSecondaryContainer : colors.onSurface;
    final corner = context.tokens.borderRadiusBadge;
    return Semantics(
      button: true,
      selected: selected,
      child: ExpressivePressable(
        color: chosen ? colors.secondaryContainer : pocketTone(context),
        shape: RoundedRectangleBorder(borderRadius: corner),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.tokens.gapLg,
              vertical: context.tokens.gapSm,
            ),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 24,
                  child: busy
                      ? const AppLoadingIndicator(size: 22, strokeWidth: 2)
                      : AppIcon(
                          icon,
                          color: chosen ? ink : colors.onSurfaceVariant,
                        ),
                ),
                SizedBox(width: context.tokens.gapMd),
                Expanded(
                  child: Text(
                    text,
                    style: theme.textTheme.titleSmall?.copyWith(color: ink),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
