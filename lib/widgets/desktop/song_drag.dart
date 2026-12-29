import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/library_playlist_drag_source.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/settings_group.dart';

final _log = AppLogger('SongDrag');

/// Songs dragged with the mouse from a row on a computer.
class SongDrag<T> {
  SongDrag({
    required this.title,
    required List<T> Function() songs,
    required FutureOr<Track?> Function(T song) track,
  }) : _read = songs,
       _track = track;

  /// The drag of the row [id] of a list holding [songs] by row id. A row in
  /// [selectedIds] brings the whole selection, in the list's order.
  static SongDrag<T>? row<T>(
    String id, {
    required Map<String, T> songs,
    required Set<String> selectedIds,
    required String Function(T song) title,
    required FutureOr<Track?> Function(T song) track,
  }) {
    if (!isDesktopPlatform) return null;
    final song = songs[id];
    if (song == null) return null;
    return SongDrag(
      title: title(song),
      songs: () => selectedIds.contains(id)
          ? [
              for (final MapEntry(:key, :value) in songs.entries)
                if (selectedIds.contains(key)) value,
            ]
          : [song],
      track: track,
    );
  }

  /// [row] for a list of Library songs.
  static SongDrag<UnifiedLibraryItem>? libraryRow(
    String id, {
    required Map<String, UnifiedLibraryItem> songs,
    required Set<String> selectedIds,
  }) => row(
    id,
    songs: songs,
    selectedIds: selectedIds,
    title: (item) => item.trackName,
    track: (item) => item.toTrack(),
  );

  /// A row that nothing selects.
  static SongDrag<UnifiedLibraryItem> single(UnifiedLibraryItem item) =>
      SongDrag(
        title: item.trackName,
        songs: () => [item],
        track: (item) => item.toTrack(),
      );

  /// The name of the song under the pointer.
  final String title;
  final List<T> Function() _read;
  final FutureOr<Track?> Function(T song) _track;

  /// Read once the drag starts, so the drop brings what the chip counted.
  late final List<T> _songs = _read();

  int get count => _songs.length;

  /// The first song, where it is known at once.
  Track? get lead => switch (_songs.isEmpty ? null : _track(_songs.first)) {
    final Track track => track,
    _ => null,
  };

  Future<List<Track>> tracks() async => [
    for (final song in _songs) ?await _track(song),
  ];
}

/// Lets the mouse drag [child] once it moves [distance] with the button held.
/// A shorter move stays a click, and a drag selects nothing. Touch keeps its
/// own gestures.
class SongDragSource extends StatelessWidget {
  const SongDragSource({super.key, required this.drag, required this.child});

  static const double distance = 8;

  /// Whether songs are on their way under the pointer.
  static final ValueNotifier<bool> dragging = ValueNotifier(false);

  /// Null leaves the row without a drag.
  final SongDrag<Object?>? drag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final drag = this.drag;
    if (!isDesktopPlatform || drag == null) return child;
    return _MouseDraggable(
      data: drag,
      maxSimultaneousDrags: 1,
      // The sidebar lies outside the page's own overlay.
      rootOverlay: true,
      dragAnchorStrategy: (_, _, _) => const Offset(-12, -8),
      onDragStarted: () => dragging.value = true,
      // Told even where the row has scrolled away by then.
      onDragCompleted: () => dragging.value = false,
      onDraggableCanceled: (_, _) => dragging.value = false,
      feedback: Builder(
        builder: (context) => LibraryPlaylistDragChip(
          trackName: drag.title,
          count: drag.count,
          song: materialRefreshedLayout(context) ? drag.lead : null,
        ),
      ),
      child: child,
    );
  }
}

class _MouseDraggable extends Draggable<SongDrag<Object?>> {
  const _MouseDraggable({
    required super.data,
    required super.child,
    required super.feedback,
    super.maxSimultaneousDrags,
    super.rootOverlay,
    super.dragAnchorStrategy,
    super.onDragStarted,
    super.onDragCompleted,
    super.onDraggableCanceled,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) => _MouseDragRecognizer()..onStart = onStart;
}

class _MouseDragRecognizer extends MultiDragGestureRecognizer {
  _MouseDragRecognizer()
    : super(
        debugOwner: null,
        supportedDevices: const {PointerDeviceKind.mouse},
        allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
      );

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _MouseDragState(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => 'mouse song drag';
}

class _MouseDragState extends MultiDragPointerState {
  _MouseDragState(super.initialPosition, super.kind, super.gestureSettings);

  @override
  void checkForResolutionAfterMove() {
    if (pendingDelta!.distance > SongDragSource.distance) {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) =>
      starter(initialPosition);
}

/// A playlist's row that takes dragged songs and is marked while they are
/// over it.
class PlaylistDropTarget extends ConsumerWidget {
  const PlaylistDropTarget({
    super.key,
    required this.playlist,
    required this.radius,
    this.inset = EdgeInsets.zero,
    required Widget this.child,
  }) : builder = null;

  /// A row that shows on its own that songs are over it.
  const PlaylistDropTarget.builder({
    super.key,
    required this.playlist,
    required Widget Function(BuildContext context, bool over) this.builder,
  }) : radius = 0,
       inset = EdgeInsets.zero,
       child = null;

  final UserPlaylistCollection playlist;

  /// The corners and the margin of the row's own fill, which the mark fits.
  final double radius;
  final EdgeInsets inset;
  final Widget? child;
  final Widget Function(BuildContext context, bool over)? builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      DragTarget<SongDrag<Object?>>(
        onAcceptWithDetails: (details) =>
            dropSongsOnPlaylist(context, ref, playlist, details.data),
        builder: (context, over, _) {
          if (builder case final builder?) {
            return builder(context, over.isNotEmpty);
          }
          final color = Theme.of(context).colorScheme.primary;
          final tint = AppMotion.effectsFast(
            context,
            const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
          );
          return Stack(
            fit: StackFit.passthrough,
            children: [
              child!,
              Positioned.fill(
                child: IgnorePointer(
                  child: Padding(
                    padding: inset,
                    child: AnimatedContainer(
                      duration: tint.duration,
                      curve: tint.curve,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(
                          color: color.withValues(alpha: over.isEmpty ? 0 : 1),
                          width: 2,
                        ),
                        color: color.withValues(alpha: over.isEmpty ? 0 : 0.1),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
}

/// Names a new playlist for the songs of [drag].
Future<void> dropSongsOnNewPlaylist(
  BuildContext context,
  WidgetRef ref,
  SongDrag<Object?> drag,
) async {
  final l10n = context.l10n;
  final List<Track> tracks;
  try {
    tracks = await drag.tracks();
  } catch (error, stack) {
    _log.e('Failed to read dragged songs', error, stack);
    if (context.mounted) {
      showAppSnackBar(context, content: Text(l10n.errorMessage(error)));
    }
    return;
  }
  if (!context.mounted) return;
  await showAddTracksToPlaylistSheet(context, ref, tracks, toNewPlaylist: true);
}

/// Adds the songs of [drag] to [playlist] and says how many it already had.
Future<void> dropSongsOnPlaylist(
  BuildContext context,
  WidgetRef ref,
  UserPlaylistCollection playlist,
  SongDrag<Object?> drag,
) async {
  final l10n = context.l10n;
  final root = Navigator.of(context, rootNavigator: true).context;
  final collections = ref.read(libraryCollectionsProvider.notifier);
  String message;
  try {
    final tracks = await drag.tracks();
    if (tracks.isEmpty) return;
    final result = await collections.addTracksToPlaylist(playlist.id, tracks);
    final added = result.addedCount;
    final existing = result.alreadyInPlaylistCount;
    message = added == 0
        ? l10n.collectionAlreadyInPlaylist(playlist.name)
        : existing > 0
        ? l10n.collectionAddedTracksToPlaylistWithExisting(
            added,
            playlist.name,
            existing,
          )
        : tracks.length == 1
        ? l10n.collectionAddedToPlaylist(playlist.name)
        : l10n.collectionAddedTracksToPlaylist(added, playlist.name);
  } catch (error, stack) {
    _log.e('Failed to add dragged songs', error, stack);
    message = l10n.errorMessage(error);
  }
  if (root.mounted) showAppSnackBar(root, content: Text(message));
}
