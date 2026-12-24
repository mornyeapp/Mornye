import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart'
    show DesktopContextMenuRegion;
import 'package:mornye/widgets/desktop/queue_entry_menu.dart';
import 'package:mornye/widgets/error_card.dart' show EmptyState;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/motion/arriving_row.dart';
import 'package:mornye/widgets/motion/selected_row_morph.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_queue_artwork.dart';
import 'package:mornye/widgets/player_queue_dismissible.dart';
import 'package:mornye/widgets/queue_actions.dart';
import 'package:mornye/widgets/queue_save_playlist.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/reorder_lift.dart';
import 'package:mornye/widgets/scaled_drag_proxy.dart';

/// [menuHeader] as in [PlayerQueueSheet.menuHeader].
Future<void> showPlayerQueueSheet(
  BuildContext context,
  ColorScheme colorScheme, {
  bool menuHeader = false,
}) => showAppModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: colorScheme.surfaceContainerHigh,
  // A short queue gets a sheet as tall as its songs.
  builder: (context) => AppScrollableSheet(
    initialSize: 0.6,
    maxSize: 0.9,
    // The sheet's own messenger, so a swipe's confirmation shows over the
    // sheet instead of behind it.
    builder: (context, scrollController) => AppScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: PlayerQueueSheet(
          colorScheme: colorScheme,
          scrollController: scrollController,
          menuHeader: menuHeader,
        ),
      ),
    ),
  ),
);

class PlayerQueueSheet extends ConsumerStatefulWidget {
  const PlayerQueueSheet({
    super.key,
    required this.colorScheme,
    required this.scrollController,
    this.embedded = false,
    this.menuHeader = false,
  });

  final ColorScheme colorScheme;
  final ScrollController scrollController;

  /// The Material phone header: the title and one More menu (save, lock,
  /// autoplay, shuffle the library). Shuffle and repeat stay in the
  /// player's footer, and the wide Shuffle library button shows only over
  /// an empty queue.
  final bool menuHeader;

  /// Shown in a panel that has its own title, such as the desktop
  /// inspector, rather than in a sheet: no title, and shuffling the library
  /// keeps the panel open.
  final bool embedded;

  @override
  ConsumerState<PlayerQueueSheet> createState() => _PlayerQueueSheetState();
}

class _PlayerQueueSheetState extends ConsumerState<PlayerQueueSheet> {
  static const _rowRadius = 16.0;

  /// The songs are one connected group: each row its own surface, this far
  /// from the next.
  static const _rowGap = 2.0;
  static final _liftSpring = SpringCurve.expressiveFast;

  /// The songs the list last showed, and those new to it since, which open
  /// their room as they come in.
  Set<String>? _shownIds;
  Set<String> _arrived = const {};

  void _noteArrivals(List<MediaItem> queue) {
    final ids = {for (final item in queue) item.id};
    final shown = _shownIds;
    _shownIds = ids;
    if (shown == null || setEquals(shown, ids)) return;
    // Only songs added to what was there; a queue replaced, as a new
    // album played, does not ease in.
    _arrived = shown.isNotEmpty && ids.containsAll(shown)
        ? ids.difference(shown)
        : const {};
    // Rows built later, as the list scrolls to them, are not arrivals.
    if (_arrived.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _arrived = const {};
      });
    }
  }

  /// Measures the first row until the list has opened at the playing song.
  GlobalKey? _firstRowKey = GlobalKey();
  bool _openScheduled = false;

  /// While the list jumps to the playing song, the rows before this index
  /// are empty boxes [_passedRowHeight] tall: a list without fixed row
  /// heights builds every row it passes, and none of these reach the screen.
  int _passedRows = 0;
  double _passedRowHeight = 0;

  /// Opens the list at the playing song, with the song before it still in
  /// view, once and without motion, so a later song change never moves it.
  void _openAtPlayingSong() {
    if (_openScheduled) return;
    _openScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tileHeight = _firstRowKey?.currentContext?.size?.height;
      final rowHeight = tileHeight == null ? null : tileHeight + _rowGap;
      final index = ref.read(currentQueueIndexProvider);
      final scroll = widget.scrollController;
      if (rowHeight != null && index > 1 && scroll.hasClients) {
        final position = scroll.position;
        final offset = ((index - 1) * rowHeight).clamp(
          0.0,
          position.maxScrollExtent,
        );
        if (offset > position.pixels) {
          // One row of margin above the first one the jump shows.
          _passedRows = (offset / rowHeight).floor() - 1;
          _passedRowHeight = rowHeight;
          scroll.jumpTo(offset);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _passedRows = 0;
            // Rows kept just above the viewport become real ones.
            if (mounted) setState(() {});
          });
        }
      }
      setState(() => _firstRowKey = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = widget.colorScheme;
    final embedded = widget.embedded;
    final queue = ref.watch(playQueueProvider).value ?? const [];
    _noteArrivals(queue);
    final currentId = ref.watch(
      currentMediaItemProvider.select((s) => s.value?.id),
    );
    if (queue.isNotEmpty && currentId != null) _openAtPlayingSong();
    // By position: a song queued twice has two rows with one id.
    final currentIndex = ref.watch(currentQueueIndexProvider);
    // A queue that got shorter leaves room its sheet gives back.
    ref.listen(playQueueProvider.select((state) => state.value?.length), (
      _,
      _,
    ) {
      if (!embedded) const SizeChangedLayoutNotification().dispatch(context);
    });
    final controller = ref.read(musicPlayerControllerProvider);
    // Locked: no reordering or swiping songs away here; adding still works.
    final locked = ref.watch(settingsProvider.select((s) => s.queueLocked));
    // A device that does not take queue edits keeps its order as well.
    final fixed = locked || !(ref.watch(queueEditableProvider).value ?? true);
    // What Clear takes away; nothing while the queue keeps its songs.
    final upcoming = fixed || currentIndex < 0
        ? const <MediaItem>[]
        : queue.sublist(currentIndex + 1);
    final songs = ref.watch(playerMediaKindProvider).isSong;
    final swipeToPlayNext = queueEntrySwipeEnabled(ref);
    final textTheme = Theme.of(context).textTheme;
    final expressive = materialExpressiveEnabled(context);
    final rowColor = settingsGroupColor(context);
    final artworkMotion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final menuHeader = widget.menuHeader && !embedded;
    final phone = materialPhoneLayout(context);
    // Material rows at every size give under a press and ease into and out
    // of playing.
    final refreshed = materialRefreshedLayout(context);
    // A computer's pointer has no swipe: a right-click offers the row's
    // actions.
    final entryMenu = isDesktopPlatform && refreshed;
    final shuffleLibrary = ExpressiveButton(
      tonal: true,
      onPressed: () => _shuffleLibrary(context, controller),
      icon: const Icon(Icons.shuffle, size: 18),
      child: Text(context.l10n.nowPlayingShuffleLibrary),
    );
    final emptyMessage = Text(
      context.l10n.nowPlayingQueueEmpty,
      style: textTheme.bodyMedium?.copyWith(
        color: colorScheme.onSurfaceVariant,
      ),
    );
    return Column(
      children: [
        if (menuHeader)
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 4, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.nowPlayingUpNext,
                    // A phone sheet's title, as every other sheet's.
                    style: phone
                        ? textTheme.titleLarge?.copyWith(
                            color: colorScheme.onSurface,
                          )
                        : textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface,
                          ),
                  ),
                ),
                _queueMenu(
                  context,
                  songs: songs,
                  locked: locked,
                  hasQueue: queue.isNotEmpty,
                  upcoming: upcoming,
                ),
              ],
            ),
          )
        else ...[
          _header(
            context,
            songs: songs,
            locked: locked,
            hasQueue: queue.isNotEmpty,
            upcoming: upcoming,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: SizedBox(width: double.infinity, child: shuffleLibrary),
          ),
        ],
        if (queue.isEmpty && materialPhoneLayout(context))
          // The shared empty state, without its badge where the sheet is low.
          Expanded(
            child: EmptyState(
              icon: Icons.queue_music,
              title: context.l10n.nowPlayingQueueEmpty,
              action: menuHeader ? shuffleLibrary : null,
            ),
          )
        else if (queue.isEmpty)
          Expanded(
            child: Center(
              child: menuHeader
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        emptyMessage,
                        SizedBox(height: context.tokens.gapLg),
                        shuffleLibrary,
                      ],
                    )
                  : emptyMessage,
            ),
          )
        else
          Expanded(
            child: _withPlayingScheme(
              context,
              artUri:
                  embedded &&
                      refreshed &&
                      currentIndex >= 0 &&
                      currentIndex < queue.length
                  ? queue[currentIndex].artUri?.toString()
                  : null,
              cover: embedded && refreshed,
              (playing) => ReorderableListView.builder(
                scrollController: widget.scrollController,
                // The last row's own gap is part of the 24 below the songs.
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24 - _rowGap),
                itemCount: queue.length,
                // A touch screen drags a row held anywhere. A computer drags
                // from the row's own handle, where the list would paint a
                // second one.
                buildDefaultDragHandles: !fixed && !_pointerPlatform(context),
                onReorderItem: (oldIndex, newIndex) {
                  if (!fixed) controller.moveQueueItem(oldIndex, newIndex);
                },
                onReorderStart: reorderPickUpTick(context),
                proxyDecorator: (child, index, animation) => ScaledDragProxy(
                  animation: animation,
                  child: materialRefreshedLayout(context)
                      ? ReorderLift(
                          animation: animation,
                          fill: rowColor,
                          landed: BorderRadius.circular(_rowRadius),
                          lifted: BorderRadius.circular(_rowRadius + 8),
                          child: child,
                        )
                      : !expressive
                      ? Material(
                          elevation: 4,
                          color: rowColor,
                          borderRadius: BorderRadius.circular(12),
                          child: child,
                        )
                      : AnimatedBuilder(
                          animation: animation,
                          child: child,
                          builder: (context, child) {
                            final t = _liftSpring.transform(animation.value);
                            return Transform.scale(
                              scale: 1 + 0.03 * t,
                              filterQuality: t != 0 ? FilterQuality.low : null,
                              child: Material(
                                elevation: 6 * t.clamp(0.0, 1.0),
                                color: rowColor,
                                borderRadius: BorderRadius.circular(
                                  _rowRadius + 8 * t,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: child,
                              ),
                            );
                          },
                        ),
                ),
                itemBuilder: (context, i) {
                  final item = queue[i];
                  if (i < _passedRows) {
                    return SizedBox(
                      key: ObjectKey(item),
                      height: _passedRowHeight,
                    );
                  }
                  final isCurrent = i == currentIndex;
                  final radius = connectedRowRadius(
                    context,
                    first: i == 0,
                    last: i == queue.length - 1,
                  );
                  // [selection] runs from 0 at rest to 1 playing; only a
                  // refreshed Material row passes the values between.
                  Widget tile(double selection, {VoidCallback? onTap}) {
                    Color mix(Color rest, Color playing) => selection == 0
                        ? rest
                        : selection == 1
                        ? playing
                        : Color.lerp(rest, playing, selection)!;
                    final playingOverlay = ColoredBox(
                      color: Colors.black.withValues(alpha: 0.45),
                      child: Center(
                        // Rows build after the sheet's build, so the playing
                        // state is watched here.
                        child: Consumer(
                          builder: (context, ref, _) => NowPlayingIndicator(
                            color: Colors.white,
                            playing: ref.watch(playbackPlayingProvider),
                          ),
                        ),
                      ),
                    );
                    return ListTile(
                      key: i == 0 ? _firstRowKey : null,
                      selected: isCurrent,
                      contentPadding: const EdgeInsetsDirectional.only(
                        start: 16,
                        end: 4,
                      ),
                      leading: _LazyArtworkRadiusMorph(
                        active: expressive && isCurrent,
                        motion: artworkMotion,
                        restingRadius: 8,
                        activeRadius: 22,
                        child: SizedBox.square(
                          dimension: 44,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              PlayerQueueArtwork(
                                item: item,
                                colorScheme: colorScheme,
                                cacheWidth: 132,
                                iconSize: 22,
                              ),
                              if (selection == 1)
                                playingOverlay
                              else if (selection > 0)
                                Opacity(
                                  opacity: selection,
                                  child: playingOverlay,
                                ),
                            ],
                          ),
                        ),
                      ),
                      title: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyLarge?.copyWith(
                          // Titles weigh as the Library's rows.
                          fontWeight: refreshed
                              ? FontWeight.lerp(
                                  FontWeight.w500,
                                  FontWeight.w700,
                                  selection,
                                )
                              : isCurrent
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: mix(
                            colorScheme.onSurface,
                            playing.onPrimaryContainer,
                          ),
                        ),
                      ),
                      subtitle: Text(
                        playerQueueSubtitle(context.l10n, ref, item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: mix(
                            colorScheme.onSurfaceVariant,
                            playing.onPrimaryContainer,
                          ),
                        ),
                      ),
                      trailing: fixed
                          ? null
                          : ReorderableDragStartListener(
                              index: i,
                              // 24dp glyph plus padding gives a 48dp drag target.
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: AppIcon(
                                  Icons.drag_handle,
                                  // It takes the playing fill's content
                                  // colour, as a Library row's control.
                                  color: refreshed
                                      ? mix(
                                          colorScheme.onSurfaceVariant,
                                          playing.onPrimaryContainer,
                                        )
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                      onTap: onTap,
                    );
                  }

                  return ArrivingRow(
                    key: ObjectKey(item),
                    arrived: _arrived.contains(item.id),
                    child: _QueueEntry(
                      onContextMenu: entryMenu
                          ? (position) => showQueueEntryMenu(
                              context,
                              ref,
                              item: item,
                              index: i,
                              current: currentIndex,
                              fixed: fixed,
                              position: position,
                            )
                          : null,
                      child: PlayerQueueDismissible(
                        enabled: !isCurrent && !fixed,
                        onRemove: () => controller.removeQueuedItem(item),
                        playNext: swipeToPlayNext
                            ? queueEntrySwipe(controller, item)
                            : null,
                        materialRadius: radius,
                        // A Material row gives under a press; the song that
                        // starts playing takes the fill and rounds into a pill.
                        child: refreshed
                            ? SelectedRowMorph(
                                selected: isCurrent,
                                restShape: RoundedRectangleBorder(
                                  borderRadius: radius,
                                ),
                                selectedShape: const StadiumBorder(),
                                restColor: rowColor,
                                selectedColor: playing.primaryContainer,
                                onTap: () => controller.jumpTo(i),
                                builder: (context, selection) =>
                                    tile(selection),
                              )
                            : Material(
                                color: isCurrent
                                    ? playing.primaryContainer
                                    : rowColor,
                                shape: RoundedRectangleBorder(
                                  borderRadius: radius,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: tile(
                                  isCurrent ? 1 : 0,
                                  onTap: () => controller.jumpTo(i),
                                ),
                              ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  /// Builds the songs with [playing], the scheme of the playing row. The
  /// sheet's own scheme is the cover's already; a computer's panel in the
  /// app scheme gives that row the cover's family from [artUri], as the
  /// player bar beside it shows, and keeps the app's theme for the rest.
  Widget _withPlayingScheme(
    BuildContext context,
    Widget Function(ColorScheme playing) build, {
    required String? artUri,
    required bool cover,
  }) {
    if (!cover) return build(widget.colorScheme);
    final outer = Theme.of(context);
    return PlayerArtworkTheme(
      artUri: artUri,
      animates: false,
      child: Builder(
        builder: (context) => Theme(
          data: outer,
          child: build(
            artUri == null ? widget.colorScheme : Theme.of(context).colorScheme,
          ),
        ),
      ),
    );
  }

  /// The title row with its buttons, as tablets and the desktop panel show
  /// it.
  Widget _header(
    BuildContext context, {
    required bool songs,
    required bool locked,
    required bool hasQueue,
    required List<MediaItem> upcoming,
  }) {
    final colorScheme = widget.colorScheme;
    final actions = _queueActions(
      context,
      songs: songs,
      hasQueue: hasQueue,
      upcoming: upcoming,
    );
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(24, 4, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: widget.embedded
                ? const SizedBox.shrink()
                : Text(
                    context.l10n.nowPlayingUpNext,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
          ),
          ExpressiveIconButton(
            selected: locked,
            tooltip: locked ? context.l10n.queueUnlock : context.l10n.queueLock,
            icon: Icon(locked ? Icons.lock : Icons.lock_open),
            foregroundColor: locked
                ? colorScheme.onSecondaryContainer
                : colorScheme.onSurfaceVariant,
            backgroundColor: locked ? colorScheme.secondaryContainer : null,
            onPressed: () =>
                ref.read(settingsProvider.notifier).setQueueLocked(!locked),
          ),
          // Autoplay, repeat and shuffle are for songs.
          if (songs) ...[
            const SizedBox(width: 4),
            PlayerPlaybackModeButton(
              mode: PlayerPlaybackMode.autoplay,
              colorScheme: colorScheme,
              secondary: true,
            ),
            const SizedBox(width: 4),
            PlayerPlaybackModeButton(
              mode: PlayerPlaybackMode.repeat,
              colorScheme: colorScheme,
              secondary: true,
            ),
            const SizedBox(width: 4),
            PlayerPlaybackModeButton(
              mode: PlayerPlaybackMode.shuffle,
              colorScheme: colorScheme,
              secondary: true,
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(width: 4),
            _moreButton(
              context,
              upcoming: upcoming,
              color: colorScheme.onSurfaceVariant,
              items: actions,
            ),
          ],
        ],
      ),
    );
  }

  /// What a More menu offers for the whole queue: saving it, emptying what
  /// comes next and going back to the queue played before.
  List<AppMenuItem<_QueueAction>> _queueActions(
    BuildContext context, {
    required bool songs,
    required bool hasQueue,
    required List<MediaItem> upcoming,
  }) {
    final l10n = context.l10n;
    final previous = ref.watch(previousQueueAvailableProvider).value ?? false;
    return [
      // Playlists are for songs.
      if (songs && hasQueue)
        AppMenuItem(
          value: _QueueAction.savePlaylist,
          label: l10n.queueSaveAsPlaylist,
          leading: const Icon(Icons.playlist_add),
        ),
      if (upcoming.isNotEmpty)
        AppMenuItem(
          value: _QueueAction.clear,
          label: l10n.queueClear,
          leading: const Icon(Icons.playlist_remove),
        ),
      if (previous)
        AppMenuItem(
          value: _QueueAction.previous,
          label: l10n.queuePrevious,
          leading: const Icon(Icons.history),
        ),
    ];
  }

  /// The phone header's one More menu: the queue's own actions, the two
  /// switches checked while on.
  Widget _queueMenu(
    BuildContext context, {
    required bool songs,
    required bool locked,
    required bool hasQueue,
    required List<MediaItem> upcoming,
  }) {
    final l10n = context.l10n;
    final autoplay = ref.watch(settingsProvider.select((s) => s.autoplay));
    return _moreButton(
      context,
      upcoming: upcoming,
      color: widget.colorScheme.onSurface,
      items: [
        ..._queueActions(
          context,
          songs: songs,
          hasQueue: hasQueue,
          upcoming: upcoming,
        ),
        AppMenuItem(
          value: _QueueAction.lock,
          label: l10n.queueLock,
          leading: Icon(locked ? Icons.lock : Icons.lock_open),
          selected: locked,
        ),
        if (songs)
          AppMenuItem(
            value: _QueueAction.autoplay,
            label: l10n.queueAutoplay,
            leading: const Icon(Icons.all_inclusive),
            selected: autoplay,
          ),
        AppMenuItem(
          value: _QueueAction.shuffleLibrary,
          label: l10n.nowPlayingShuffleLibrary,
          leading: const Icon(Icons.shuffle),
        ),
      ],
    );
  }

  Widget _moreButton(
    BuildContext context, {
    required List<MediaItem> upcoming,
    required Color color,
    required List<AppMenuItem<_QueueAction>> items,
  }) => AppMenuButton<_QueueAction>(
    key: const ValueKey('queue-more'),
    tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
    icon: AppIcon(Icons.more_vert, color: color),
    items: items,
    onSelected: (action) {
      final controller = ref.read(musicPlayerControllerProvider);
      final settings = ref.read(settingsProvider);
      final notifier = ref.read(settingsProvider.notifier);
      switch (action) {
        case _QueueAction.savePlaylist:
          saveQueueAsPlaylist(context, ref);
        case _QueueAction.clear:
          clearUpNext(context, controller, upcoming);
        case _QueueAction.previous:
          goToPreviousQueue(context, controller);
        case _QueueAction.lock:
          notifier.setQueueLocked(!settings.queueLocked);
        case _QueueAction.autoplay:
          notifier.setAutoplay(!settings.autoplay);
        case _QueueAction.shuffleLibrary:
          _shuffleLibrary(context, controller);
      }
    },
  );

  Future<void> _shuffleLibrary(
    BuildContext context,
    MusicPlayerController controller,
  ) async {
    try {
      if (!await controller.shuffleLibrary()) {
        if (!context.mounted) return;
        showAppSnackBar(
          context,
          content: Text(context.l10n.nowPlayingLibraryEmpty),
        );
        return;
      }
      if (context.mounted && !widget.embedded) {
        Navigator.of(context).maybePop();
      }
    } catch (e) {
      if (!context.mounted) return;
      showAppSnackBar(
        context,
        content: Text(
          context.l10n.nowPlayingShuffleLibraryFailed(context.friendlyError(e)),
        ),
      );
    }
  }
}

enum _QueueAction {
  savePlaylist,
  clear,
  previous,
  lock,
  autoplay,
  shuffleLibrary,
}

/// A queue row with its gap below; [onContextMenu] opens the row's menu.
class _QueueEntry extends StatelessWidget {
  const _QueueEntry({required this.onContextMenu, required this.child});

  final ValueChanged<Offset>? onContextMenu;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: _PlayerQueueSheetState._rowGap),
    child: DesktopContextMenuRegion(onContextMenu: onContextMenu, child: child),
  );
}

/// Whether [ReorderableListView] paints its own drag handle here, as it does
/// on a computer.
bool _pointerPlatform(BuildContext context) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux => true,
      _ => false,
    };

/// Morphs a queue row's artwork corner radius lazily so non-current rows avoid
/// allocating an [AnimationController] or [Ticker].
class _LazyArtworkRadiusMorph extends StatefulWidget {
  const _LazyArtworkRadiusMorph({
    required this.active,
    required this.motion,
    required this.restingRadius,
    required this.activeRadius,
    required this.child,
  });

  final bool active;
  final AppMotionSpec motion;
  final double restingRadius;
  final double activeRadius;
  final Widget child;

  @override
  State<_LazyArtworkRadiusMorph> createState() =>
      _LazyArtworkRadiusMorphState();
}

// Each morph makes a new controller, so this provides more than one ticker.
class _LazyArtworkRadiusMorphState extends State<_LazyArtworkRadiusMorph>
    with TickerProviderStateMixin {
  AnimationController? _controller;
  late double _resting = widget.active ? 1.0 : 0.0;

  @override
  void didUpdateWidget(_LazyArtworkRadiusMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    final target = widget.active ? 1.0 : 0.0;
    if (widget.motion.duration == Duration.zero) {
      _disposeController();
      _resting = target;
      return;
    }
    final controller = _controller ??= AnimationController(
      vsync: this,
      value: _resting,
    )..addStatusListener(_onStatus);
    controller.animateTo(
      target,
      duration: widget.motion.duration,
      curve: widget.motion.curve,
    );
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.active) {
      _resting = 0.0;
      _disposeController();
      if (mounted) setState(() {});
    } else if (status == AnimationStatus.completed && widget.active) {
      _resting = 1.0;
      _disposeController();
      if (mounted) setState(() {});
    }
  }

  void _disposeController() {
    final controller = _controller;
    if (controller == null) return;
    _controller = null;
    controller
      ..removeStatusListener(_onStatus)
      ..dispose();
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  Widget _clip(double progress) {
    final radius =
        widget.restingRadius +
        (widget.activeRadius - widget.restingRadius) * progress;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius.clamp(0.0, 22.0)),
      child: widget.child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return _clip(_resting);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => _clip(controller.value.clamp(0.0, 1.0)),
    );
  }
}
