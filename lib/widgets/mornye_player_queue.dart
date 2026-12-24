import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoColors, CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderSliverMultiBoxAdaptor;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_queue_panel_row.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_queue_artwork.dart';
import 'package:mornye/widgets/player_queue_dismissible.dart';
import 'package:mornye/widgets/queue_actions.dart';
import 'package:mornye/widgets/queue_save_playlist.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/scaled_drag_proxy.dart';

/// Upcoming tracks share the player's artwork backdrop and transport controls.
class MornyePlayerQueue extends ConsumerStatefulWidget {
  const MornyePlayerQueue({
    super.key,
    required this.colorScheme,
    this.foreground = Colors.white,
    this.panel = false,
    this.modeLabels = false,
  });

  final ColorScheme colorScheme;

  /// Text and glyphs: white over the player's artwork, the theme's text
  /// color on a plain panel.
  final Color foreground;

  /// Drawn in the desktop side panel: slimmer mode buttons, a one-line
  /// heading and a hairline under it, as in a native music library app.
  final bool panel;

  /// With [panel]: the wide panel of the desktop Now Playing, whose 33 pt
  /// mode buttons name their mode beside the glyph.
  final bool modeLabels;

  @override
  ConsumerState<MornyePlayerQueue> createState() => _MornyePlayerQueueState();
}

class _MornyePlayerQueueState extends ConsumerState<MornyePlayerQueue> {
  static const _placeId = ValueKey('mornye-player-queue-rows');
  final _listKey = GlobalKey();

  /// On the frame that opens the list where it was left, the rows above
  /// that place are empty boxes [_passedRowHeight] tall: a list without
  /// fixed row heights builds every row it passes, and none of these reach
  /// the screen.
  int _passedRows = 0;
  double _passedRowHeight = 0;

  /// The panel's marked song, which a click marks before a double click
  /// plays it.
  MediaItem? _marked;

  @override
  void initState() {
    super.initState();
    final place = PageStorage.maybeOf(
      context,
    )?.readState(context, identifier: _placeId);
    if (place case (
      rows: final int rows,
      height: final double height,
    ) when rows > 0 && height > 0) {
      _passedRows = rows;
      _passedRowHeight = height;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _passedRows = 0);
      });
    }
  }

  /// Keeps, next to the scroll offset the list restores by itself, the first
  /// row the list holds there and a row's height.
  bool _rememberPlace(ScrollEndNotification notification) {
    if (notification.depth == 0) {
      // The list lays out for where the scroll ended at the end of the frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _savePlace();
      });
    }
    return false;
  }

  void _savePlace() {
    final list = _listKey.currentContext?.findRenderObject();
    ({int rows, double height})? place;
    if (list is RenderSliverMultiBoxAdaptor) {
      final first = list.firstChild;
      if (first != null) {
        place = (rows: list.indexOf(first), height: first.size.height);
      }
    }
    PageStorage.maybeOf(
      context,
    )?.writeState(context, place, identifier: _placeId);
  }

  /// The queue's own actions, in a menu at the button that opened it.
  Future<void> _showActions(
    BuildContext button,
    List<(IconData, String, VoidCallback)> actions,
  ) async {
    final action = await showMornyeContextMenu<VoidCallback>(
      context: button,
      builder: (menu) => MornyeContextMenu(
        dense: true,
        groups: [
          [
            for (final (icon, label, run) in actions)
              MornyeMenuAction(
                icon: icon,
                label: label,
                onPressed: () => Navigator.of(menu).pop(run),
              ),
          ],
        ],
      ),
    );
    if (mounted) action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = widget.colorScheme;
    final queue = ref.watch(playQueueProvider).value ?? const <MediaItem>[];
    final playback = ref.watch(
      playbackStateProvider.select(
        (state) => (
          shuffle: state.value?.shuffleMode == AudioServiceShuffleMode.all,
          repeat: state.value?.repeatMode ?? AudioServiceRepeatMode.none,
        ),
      ),
    );
    final start = ref.watch(currentQueueIndexProvider) + 1;
    final count = queue.length - start;
    final controller = ref.read(musicPlayerControllerProvider);
    final autoMix = ref.watch(settingsProvider.select((s) => s.autoMix));
    final autoplay = ref.watch(settingsProvider.select((s) => s.autoplay));
    // Locked: no reordering or swiping songs away here; adding still works.
    final locked = ref.watch(settingsProvider.select((s) => s.queueLocked));
    // A device that does not take queue edits keeps its order as well.
    final fixed = locked || !(ref.watch(queueEditableProvider).value ?? true);
    final songs = ref.watch(playerMediaKindProvider).isSong;
    final swipeToPlayNext = queueEntrySwipeEnabled(ref);
    final type = Theme.of(context).textTheme;
    final fg = widget.foreground;
    final panelLook = widget.panel;
    final previous = ref.watch(previousQueueAvailableProvider).value ?? false;
    final actions = <(IconData, String, VoidCallback)>[
      // Playlists are for songs.
      if (songs && queue.isNotEmpty)
        (
          Icons.playlist_add,
          context.l10n.queueSaveAsPlaylist,
          () => saveQueueAsPlaylist(context, ref),
        ),
      // The computer's panel has its own Clear beside the title.
      if (!panelLook && start > 0 && count > 0 && !fixed)
        (
          Icons.playlist_remove,
          context.l10n.queueClear,
          () => clearUpNext(context, controller, queue.sublist(start)),
        ),
      if (previous)
        (
          Icons.history,
          context.l10n.queuePrevious,
          () => goToPreviousQueue(context, controller),
        ),
    ];
    // Content on a selected mode button, which is filled with [fg].
    final onFg = ThemeData.estimateBrightnessForColor(fg) == Brightness.light
        ? Colors.black
        : Colors.white;
    final repeatLabel = switch (playback.repeat) {
      AudioServiceRepeatMode.one => context.l10n.nowPlayingRepeatOne,
      AudioServiceRepeatMode.none => context.l10n.nowPlayingRepeatOff,
      _ => context.l10n.nowPlayingRepeatAll,
    };

    Widget modeButton({
      required IconData icon,
      required String label,
      required bool selected,
      required VoidCallback onPressed,
    }) => Expanded(
      child: Semantics(
        selected: selected,
        child: Tooltip(
          message: label,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: fg.withValues(alpha: selected ? 0.3 : 0.12),
              foregroundColor: fg,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              shape: const StadiumBorder(),
            ),
            onPressed: onPressed,
            child: Icon(icon, semanticLabel: label, size: 24),
          ),
        ),
      ),
    );

    // Desktop shuffle and repeat live in the player capsule, so the
    // panel keeps only the two wide queue modes, drawn as their icons.
    Widget desktopModeButton({
      required IconData icon,
      required String label,
      required String stateLabel,
      required bool selected,
      required VoidCallback onPressed,
    }) => Expanded(
      child: Semantics(
        selected: selected,
        label: stateLabel,
        excludeSemantics: true,
        button: true,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: fg.withValues(alpha: selected ? 0.82 : 0.12),
            // The panel dims an off mode's glyph and name.
            foregroundColor: selected
                ? onFg
                : fg.withValues(alpha: panelLook ? 0.45 : 1),
            minimumSize: Size(
              0,
              panelLook ? (widget.modeLabels ? 33 : 30) : 36,
            ),
            // The panel's buttons keep their 30pt over the compact density.
            visualDensity: panelLook ? VisualDensity.standard : null,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: const StadiumBorder(),
            textStyle: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontSize: 12),
          ),
          onPressed: onPressed,
          child: widget.modeLabels
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                )
              : Icon(icon, semanticLabel: label, size: 20),
        ),
      ),
    );

    final list = CustomScrollView(
      key: const PageStorageKey('mornye-player-queue'),
      slivers: [
        SliverPadding(
          // The panel insets its rows itself, so its hairline runs edge to
          // edge.
          padding: EdgeInsets.symmetric(
            horizontal: panelLook
                ? 0
                : isDesktopPlatform
                ? 16
                : 28,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Shuffle, repeat, autoplay and AutoMix are for songs.
                if (songs && isDesktopPlatform)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: panelLook ? 10 : 0,
                    ),
                    child: Row(
                      children: [
                        desktopModeButton(
                          icon: CupertinoIcons.infinite,
                          label: context.l10n.queueAutoplay,
                          stateLabel: autoplay
                              ? context.l10n.autoplayOn
                              : context.l10n.autoplayOff,
                          selected: autoplay,
                          onPressed: () => ref
                              .read(settingsProvider.notifier)
                              .setAutoplay(!autoplay),
                        ),
                        SizedBox(width: panelLook ? 8 : 12),
                        desktopModeButton(
                          icon: CupertinoIcons.arrow_merge,
                          label: context.l10n.queueAutoMix,
                          stateLabel: autoMix
                              ? context.l10n.autoMixOn
                              : context.l10n.autoMixOff,
                          selected: autoMix,
                          onPressed: () => ref
                              .read(settingsProvider.notifier)
                              .setAutoMix(!autoMix),
                        ),
                      ],
                    ),
                  )
                else if (songs)
                  Row(
                    children: [
                      modeButton(
                        icon: CupertinoIcons.shuffle,
                        label: playback.shuffle
                            ? context.l10n.nowPlayingShuffleOn
                            : context.l10n.nowPlayingPlayInOrder,
                        selected: playback.shuffle,
                        onPressed: () =>
                            controller.setShuffle(!playback.shuffle),
                      ),
                      const SizedBox(width: 12),
                      modeButton(
                        icon: playback.repeat == AudioServiceRepeatMode.one
                            ? CupertinoIcons.repeat_1
                            : CupertinoIcons.repeat,
                        label: repeatLabel,
                        selected:
                            playback.repeat != AudioServiceRepeatMode.none,
                        onPressed: () =>
                            controller.setRepeatMode(switch (playback.repeat) {
                              AudioServiceRepeatMode.none =>
                                AudioServiceRepeatMode.all,
                              AudioServiceRepeatMode.all =>
                                AudioServiceRepeatMode.one,
                              _ => AudioServiceRepeatMode.none,
                            }),
                      ),
                      const SizedBox(width: 12),
                      modeButton(
                        icon: CupertinoIcons.infinite,
                        label: autoplay
                            ? context.l10n.autoplayOn
                            : context.l10n.autoplayOff,
                        selected: autoplay,
                        onPressed: () => ref
                            .read(settingsProvider.notifier)
                            .setAutoplay(!autoplay),
                      ),
                      const SizedBox(width: 12),
                      modeButton(
                        icon: CupertinoIcons.arrow_merge,
                        label: autoMix
                            ? context.l10n.autoMixOn
                            : context.l10n.autoMixOff,
                        selected: autoMix,
                        onPressed: () => ref
                            .read(settingsProvider.notifier)
                            .setAutoMix(!autoMix),
                      ),
                    ],
                  ),
                Padding(
                  padding: panelLook
                      ? const EdgeInsetsDirectional.fromSTEB(15.5, 9.5, 8, 2)
                      : const EdgeInsets.symmetric(vertical: 12),
                  // The panel's title stays level with its 28 pt buttons
                  // whether or not a line follows it.
                  child: Row(
                    crossAxisAlignment: panelLook
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (panelLook) const SizedBox(height: 3.75),
                            Text(
                              context.l10n.mornyeContinuePlaying,
                              maxLines: panelLook ? 1 : null,
                              overflow: panelLook
                                  ? TextOverflow.ellipsis
                                  : null,
                              style: panelLook
                                  ? type.titleLarge?.copyWith(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      height: 1.3,
                                      color: fg,
                                    )
                                  : type.titleLarge?.copyWith(color: fg),
                            ),
                            if (songs &&
                                autoplay &&
                                playback.repeat == AudioServiceRepeatMode.none)
                              Padding(
                                padding: panelLook
                                    ? const EdgeInsets.only(bottom: 3.75)
                                    : EdgeInsets.zero,
                                child: Text(
                                  context.l10n.autoplayFromLibrary,
                                  style: panelLook
                                      ? type.bodyMedium?.copyWith(
                                          fontSize: 13,
                                          color: fg.withValues(alpha: 0.4),
                                        )
                                      : type.bodySmall?.copyWith(
                                          color: fg.withValues(alpha: 0.7),
                                        ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      // Measured: Clear is 13 pt systemRed on the title's
                      // baseline.
                      if (panelLook && count > 0 && !fixed)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            top: 3.75,
                            end: 8,
                          ),
                          child: CupertinoButton(
                            key: const ValueKey('queue-panel-clear'),
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            onPressed: () => clearUpNext(
                              context,
                              controller,
                              queue.sublist(start),
                            ),
                            child: Text(
                              context.l10n.dialogClear,
                              style: type.bodyMedium?.copyWith(
                                fontSize: 13,
                                height: 19.5 / 13,
                                color: CupertinoColors.systemRed.resolveFrom(
                                  context,
                                ),
                              ),
                            ),
                          ),
                        ),
                      // A toggle: a fill marks it on, as on the mode buttons.
                      Semantics(
                        toggled: locked,
                        child: IconButton(
                          tooltip: locked
                              ? context.l10n.queueUnlock
                              : context.l10n.queueLock,
                          isSelected: locked,
                          style: IconButton.styleFrom(
                            minimumSize: Size.square(panelLook ? 28 : 44),
                            fixedSize: panelLook ? const Size.square(28) : null,
                            padding: panelLook ? EdgeInsets.zero : null,
                            foregroundColor: fg,
                            backgroundColor: fg.withValues(
                              alpha: locked ? 0.3 : 0,
                            ),
                          ),
                          icon: Icon(
                            locked
                                ? CupertinoIcons.lock_fill
                                : CupertinoIcons.lock_open,
                            size: panelLook ? 17 : 20,
                          ),
                          onPressed: () => ref
                              .read(settingsProvider.notifier)
                              .setQueueLocked(!locked),
                        ),
                      ),
                      if (actions.isNotEmpty)
                        Builder(
                          builder: (button) => CompactMenuPress(
                            onOpen: () => _showActions(button, actions),
                            builder: (context, onPressed) => IconButton(
                              key: const ValueKey('queue-more'),
                              tooltip: MaterialLocalizations.of(
                                context,
                              ).moreButtonTooltip,
                              style: IconButton.styleFrom(
                                minimumSize: Size.square(panelLook ? 28 : 44),
                                fixedSize: panelLook
                                    ? const Size.square(28)
                                    : null,
                                padding: panelLook ? EdgeInsets.zero : null,
                                foregroundColor: fg,
                              ),
                              icon: Icon(
                                CupertinoIcons.ellipsis,
                                size: panelLook ? 17 : 20,
                              ),
                              onPressed: onPressed,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (panelLook)
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: fg.withValues(alpha: 0.15),
                  ),
              ],
            ),
          ),
        ),
        if (count == 0)
          SliverPadding(
            padding: const EdgeInsets.all(28),
            sliver: SliverToBoxAdapter(
              child: Text(
                queue.isEmpty
                    ? context.l10n.nowPlayingQueueEmpty
                    : context.l10n.nowPlayingNothingQueuedAfter,
                style: type.bodyMedium?.copyWith(
                  color: fg.withValues(alpha: 0.7),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              panelLook ? 0 : 16,
              0,
              panelLook ? 0 : 16,
              8,
            ),
            sliver: SliverReorderableList(
              key: _listKey,
              itemCount: count,
              onReorderItem: (oldIndex, newIndex) {
                if (!fixed) {
                  controller.moveQueueItem(start + oldIndex, start + newIndex);
                }
              },
              proxyDecorator: (child, index, animation) => ScaledDragProxy(
                animation: animation,
                child: Material(
                  color: colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                  child: child,
                ),
              ),
              itemBuilder: (context, index) {
                final item = queue[start + index];
                if (index < _passedRows) {
                  return SizedBox(
                    key: ObjectKey(item),
                    height: _passedRowHeight,
                  );
                }
                if (panelLook) {
                  // The whole row drags; its menu removes it.
                  final row = MornyeQueuePanelRow(
                    item: item,
                    colorScheme: colorScheme,
                    foreground: fg,
                    subtitle: playerQueueSubtitle(context.l10n, ref, item),
                    marked: identical(_marked, item),
                    onMark: () => setState(() => _marked = item),
                    onPlay: () => controller.jumpTo(start + index),
                    onMenu: (anchor) => showQueuePanelEntryMenu(
                      context,
                      ref,
                      item: item,
                      index: start + index,
                      first: start,
                      locked: fixed,
                      anchor: anchor,
                    ),
                  );
                  return KeyedSubtree(
                    key: ObjectKey(item),
                    child: fixed
                        ? row
                        : ReorderableDragStartListener(
                            index: index,
                            child: row,
                          ),
                  );
                }
                return PlayerQueueDismissible(
                  key: ObjectKey(item),
                  enabled: !fixed,
                  onRemove: () => controller.removeQueuedItem(item),
                  playNext: swipeToPlayNext
                      ? queueEntrySwipe(controller, item)
                      : null,
                  child: ListTile(
                    contentPadding: const EdgeInsetsDirectional.only(start: 12),
                    minTileHeight: 55,
                    minVerticalPadding: 6,
                    leading: ClipPath(
                      clipper: const ShapeBorderClipper(
                        shape: MornyeSquircleBorder(6),
                      ),
                      child: SizedBox.square(
                        dimension: 40,
                        child: PlayerQueueArtwork(
                          item: item,
                          colorScheme: colorScheme,
                          cacheWidth: 120,
                          iconSize: 22,
                        ),
                      ),
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.bodyLarge?.copyWith(color: fg),
                    ),
                    subtitle: Text(
                      playerQueueSubtitle(context.l10n, ref, item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.bodySmall?.copyWith(
                        color: fg.withValues(alpha: 0.7),
                      ),
                    ),
                    trailing: fixed
                        ? null
                        : ReorderableDragStartListener(
                            index: index,
                            child: ColoredBox(
                              color: Colors.transparent,
                              child: SizedBox.square(
                                dimension: 44,
                                child: Icon(
                                  CupertinoIcons.line_horizontal_3,
                                  color: fg.withValues(alpha: 0.38),
                                ),
                              ),
                            ),
                          ),
                    onTap: () => controller.jumpTo(start + index),
                  ),
                );
              },
            ),
          ),
      ],
    );
    return NotificationListener<ScrollEndNotification>(
      onNotification: _rememberPlace,
      child: list,
    );
  }
}
