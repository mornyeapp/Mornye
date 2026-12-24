import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_track_navigation.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopWindowActive;
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_queue_artwork.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/song_share_sheet.dart';

/// The fill of a marked Up Next row: 0,93,205 where the accent is
/// 10,132,255, a little lighter than a song list's.
Color queuePanelSelectionColor(ColorScheme scheme) {
  final accent = HSLColor.fromColor(scheme.primary);
  return accent
      .withHue((accent.hue + 2.6) % 360)
      .withLightness(accent.lightness * 0.775)
      .toColor();
}

/// A song of the desktop Up Next panel, measured from the reference app: a
/// 48 pt row with a 34 pt cover, two lines over a rule and a More button
/// whose dots take the accent while the pointer is on the row. A click
/// marks it, a double click plays it and a right click opens its menu.
class MornyeQueuePanelRow extends StatefulWidget {
  const MornyeQueuePanelRow({
    super.key,
    required this.item,
    required this.colorScheme,
    required this.foreground,
    required this.subtitle,
    required this.marked,
    required this.onMark,
    required this.onPlay,
    required this.onMenu,
  });

  static const height = 48.0;

  final MediaItem item;
  final ColorScheme colorScheme;
  final Color foreground;
  final String subtitle;
  final bool marked;
  final VoidCallback onMark;
  final VoidCallback onPlay;

  /// Opens the row's menu at a point or under the More button, given on
  /// screen.
  final ValueChanged<Rect> onMenu;

  @override
  State<MornyeQueuePanelRow> createState() => _MornyeQueuePanelRowState();
}

class _MornyeQueuePanelRowState extends State<MornyeQueuePanelRow> {
  final _moreKey = GlobalKey();
  bool _hovered = false;

  void _openFromMore() {
    final box = _moreKey.currentContext?.findRenderObject();
    if (box is! RenderBox) return;
    widget.onMenu(box.localToGlobal(Offset.zero) & box.size);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: desktopWindowActive,
    builder: (context, active, _) => _buildRow(context, active: active),
  );

  /// In a window in the background a marked row turns gray and keeps its
  /// text colors, as the reference's does.
  Widget _buildRow(BuildContext context, {required bool active}) {
    final scheme = widget.colorScheme;
    final marked = widget.marked && active;
    final type = Theme.of(context).textTheme;
    final dots = marked
        ? Colors.white
        : _hovered
        ? scheme.primary
        : scheme.onSurfaceVariant;
    final Color? fill = marked
        ? queuePanelSelectionColor(scheme)
        : widget.marked
        ? widget.foreground.withValues(alpha: 0.15)
        : null;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => handleDesktopRowMarkClick(
          widget.item,
          select: (_) => widget.onMark(),
          mark: widget.onMark,
          activate: widget.onPlay,
        ),
        onSecondaryTapUp: (details) =>
            widget.onMenu(details.globalPosition & Size.zero),
        child: SizedBox(
          height: MornyeQueuePanelRow.height,
          child: Stack(
            children: [
              // The rule runs from the text to 16 pt before the panel's end.
              PositionedDirectional(
                start: 61.5,
                end: 16,
                bottom: 0,
                height: 1,
                child: ColoredBox(
                  color: widget.foreground.withValues(alpha: 0.15),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 5.5),
                      ClipPath(
                        clipper: const ShapeBorderClipper(
                          shape: MornyeSquircleBorder(4),
                        ),
                        child: SizedBox.square(
                          dimension: 34,
                          child: PlayerQueueArtwork(
                            item: widget.item,
                            colorScheme: scheme,
                            cacheWidth: 102,
                            iconSize: 18,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // The two lines sit 1 pt above the row's middle.
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.bodyMedium?.copyWith(
                                  fontSize: 13,
                                  height: 16 / 13,
                                  color: marked
                                      ? Colors.white
                                      : widget.foreground,
                                ),
                              ),
                              Text(
                                widget.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.bodySmall?.copyWith(
                                  fontSize: 11,
                                  height: 14 / 11,
                                  color: marked
                                      ? Colors.white
                                      : widget.foreground.withValues(
                                          alpha: 0.4,
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        key: _moreKey,
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).showMenuTooltip,
                        style: IconButton.styleFrom(
                          fixedSize: const Size.square(28),
                          minimumSize: const Size.square(28),
                          padding: EdgeInsets.zero,
                          foregroundColor: dots,
                          overlayColor: Colors.transparent,
                        ),
                        icon: const Icon(CupertinoIcons.ellipsis, size: 17),
                        onPressed: _openFromMore,
                      ),
                      const SizedBox(width: 8.5),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The menu of [item], a song of the Up Next panel at [index] in the queue,
/// opened at [anchor]: the reference app's entries this app has.
/// [first] is the index right after the playing song; a [locked] queue
/// neither moves nor drops songs.
Future<void> showQueuePanelEntryMenu(
  BuildContext context,
  WidgetRef ref, {
  required MediaItem item,
  required int index,
  required int first,
  required bool locked,
  required Rect anchor,
}) async {
  final l10n = context.l10n;
  final controller = ref.read(musicPlayerControllerProvider);
  final song = mediaKindOf(item).isSong;
  final track = ref.read(playerCollectionTrackProvider(item)).value;
  final loved =
      track != null && ref.read(libraryCollectionsProvider).isLoved(track);
  MornyeMenuAction row(
    BuildContext menuContext,
    String value,
    String label, {
    IconData? icon,
    bool disclosure = false,
    bool selected = false,
  }) => MornyeMenuAction(
    icon: icon,
    label: label,
    disclosure: disclosure,
    selected: selected,
    onPressed: () => Navigator.of(menuContext).pop(value),
  );

  final action = await showMornyeContextMenu<String>(
    context: context,
    anchor: anchor,
    maxWidth: 240,
    builder: (menuContext) => MornyeContextMenu(
      dense: true,
      groups: [
        if (!locked) [row(menuContext, 'remove', l10n.queueRemoveEntry)],
        if (!locked && index > first)
          [row(menuContext, 'next', l10n.trackPlayNext)],
        if (song) ...[
          [
            row(
              menuContext,
              'playlist',
              l10n.collectionAddToPlaylist,
              disclosure: true,
            ),
          ],
          [
            row(
              menuContext,
              'favorite',
              loved ? l10n.mornyeFavorited : l10n.mornyeFavorite,
              selected: loved,
            ),
          ],
          [
            if ((item.album ?? '').trim().isNotEmpty)
              row(menuContext, 'album', l10n.homeGoToAlbum),
            if ((item.artist ?? '').trim().isNotEmpty)
              row(menuContext, 'artist', l10n.mornyeGoToArtist),
          ],
          [
            row(
              menuContext,
              'share',
              l10n.trackMetadataShare,
              icon: CupertinoIcons.share,
              disclosure: true,
            ),
          ],
        ],
      ],
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'remove':
      controller.removeQueuedItem(item);
    case 'next':
      // The queue can move on while the menu is open.
      final queue = ref.read(playQueueProvider).value ?? const [];
      final next = ref.read(currentQueueIndexProvider) + 1;
      var from = queue.indexWhere((entry) => identical(entry, item));
      // A cover read since then, or a paired device's next report, makes the
      // entry anew. It has not come nearer the end meanwhile.
      if (from < 0 && queue.isNotEmpty) {
        from = queue.lastIndexWhere(
          (entry) => entry.id == item.id,
          index.clamp(0, queue.length - 1),
        );
      }
      if (from > next) controller.moveQueueItem(from, next);
    case 'playlist':
      await _withTrack(
        context,
        ref,
        item,
        (track) => showAddTrackToPlaylistSheet(context, ref, track),
      );
    case 'favorite':
      await _withTrack(
        context,
        ref,
        item,
        (track) =>
            ref.read(libraryCollectionsProvider.notifier).toggleLoved(track),
      );
    case 'album':
      await openPlayingAlbum(
        context,
        ref,
        mediaItem: item,
        source: item.extras?['source']?.toString() ?? '',
      );
    case 'artist':
      await openPlayingArtist(context, ref, item);
    case 'share':
      await showSongShare(
        context,
        title: item.title,
        artist: item.artist ?? '',
      );
  }
}

/// Runs [act] on the Library's own record of [item].
Future<void> _withTrack(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
  Future<Object?> Function(Track track) act,
) async {
  try {
    final provider = playerCollectionTrackProvider(item);
    if (ref.read(provider).hasError) ref.invalidate(provider);
    final track = await ref.read(provider.future);
    if (!context.mounted) return;
    await act(track);
  } catch (error) {
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.snackbarError(context.friendlyError(error))),
    );
  }
}
