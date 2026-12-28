import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/reorder_lift.dart' show DragHandleArea;
import 'package:mornye/widgets/scaled_drag_proxy.dart';
import 'package:mornye/widgets/track_card.dart';

/// Editing has its own drag gestures, leaving normal track selection intact.
class CollectionReorderSliver extends StatefulWidget {
  const CollectionReorderSliver({
    super.key,
    required this.entries,
    required this.onReorder,
    required this.onDraggingChanged,
    this.enabled = true,
  });

  final List<CollectionTrackEntry> entries;
  final void Function(int oldIndex, int newIndex) onReorder;
  final ValueChanged<bool> onDraggingChanged;
  final bool enabled;

  @override
  State<CollectionReorderSliver> createState() =>
      _CollectionReorderSliverState();
}

class _CollectionReorderSliverState extends State<CollectionReorderSliver> {
  int? _dragStartIndex;

  void _finishDragging() {
    _dragStartIndex = null;
    if (mounted) widget.onDraggingChanged(false);
  }

  /// On a Material computer the rows stand in for the song table, so their
  /// boxes start where its box does, past the table's margin.
  double _tableEdge(BuildContext context) =>
      isDesktopPlatform && !context.isMornye
      ? (TrackTableLayout.materialMargin - context.tokens.gapLg).clamp(
          0.0,
          double.infinity,
        )
      : 0;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.symmetric(
      horizontal: wideListInset(context) + _tableEdge(context),
    ),
    sliver: SliverReorderableList(
      proxyDecorator: context.isMornye && isDesktopPlatform
          ? _desktopDragImage
          : ScaledDragProxy.plain,
      itemCount: widget.entries.length,
      onReorderItem: (oldIndex, newIndex) {
        widget.onReorder(oldIndex, newIndex);
        _finishDragging();
      },
      onReorderStart: (index) {
        _dragStartIndex = index;
        HapticFeedback.selectionClick();
        widget.onDraggingChanged(true);
      },
      onReorderEnd: (index) {
        final start = _dragStartIndex;
        if (start == null) return;
        final destination = index > start ? index - 1 : index;
        // Changed drops commit after the proxy finishes returning to its row.
        if (destination == start) _finishDragging();
      },
      itemBuilder: (context, index) {
        final entry = widget.entries[index];
        return ReorderableDelayedDragStartListener(
          key: ValueKey(entry.key),
          enabled: widget.enabled,
          index: index,
          child: Listener(
            onPointerCancel: (_) {
              if (_dragStartIndex == index) _finishDragging();
            },
            child: Semantics(
              customSemanticsActions: {
                if (widget.enabled && index > 0)
                  CustomSemanticsAction(label: context.l10n.queueMoveUp): () =>
                      widget.onReorder(index, index - 1),
                if (widget.enabled && index < widget.entries.length - 1)
                  CustomSemanticsAction(
                    label: context.l10n.queueMoveDown,
                  ): () =>
                      widget.onReorder(index, index + 1),
              },
              // Material joins the filled rows, as in the list being edited;
              // Mornye on a computer keeps the song table's compact rows.
              child: context.isMornye && isDesktopPlatform
                  ? _desktopRow(context, entry, index)
                  : TrackCardSegment.at(
                      index: index,
                      count: widget.entries.length,
                      child: _row(context, entry, index),
                    ),
            ),
          ),
        );
      },
    ),
  );

  /// The row being dragged on a Mornye computer, lifted on the window color
  /// so it does not mix with the rows it passes over.
  static Widget _desktopDragImage(
    Widget child,
    int index,
    Animation<double> animation,
  ) => ScaledDragProxy.plain(
    Builder(
      builder: (context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(6),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: child,
      ),
    ),
    index,
    animation,
  );

  /// A Mornye desktop row on the song table's columns: the position in gray
  /// where the table shows its numbers, a 32 pt cover, the title over the
  /// artist, a hairline and a gray grab handle at the end.
  Widget _desktopRow(
    BuildContext context,
    CollectionTrackEntry entry,
    int index,
  ) {
    final track = entry.track;
    final scheme = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    final coverStart = TrackTableLayout.titleStartFor(context);
    const cover = 32.0;
    const coverGap = 10.0;
    const endGutter = TrackTableLayout.libraryGutter;
    final coverUrl = track.coverUrl;
    return SizedBox(
      height: 44,
      child: Stack(
        children: [
          PositionedDirectional(
            start: coverStart + cover + coverGap,
            end: endGutter,
            bottom: 0,
            height: 1,
            child: ColoredBox(color: scheme.onSurface.withValues(alpha: 0.15)),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: endGutter - 6),
            child: Row(
              children: [
                SizedBox(
                  width: coverStart - TrackTableLayout.gap,
                  child: Text(
                    '${index + 1}',
                    textAlign: TextAlign.end,
                    style: type.bodyMedium?.copyWith(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: TrackTableLayout.gap),
                SizedBox.square(
                  dimension: cover,
                  child: coverUrl != null && coverUrl.isNotEmpty
                      ? LocalOrNetworkCoverImage(
                          url: coverUrl,
                          width: cover,
                          height: cover,
                          borderRadius: BorderRadius.circular(4),
                          networkCacheWidth: 96,
                          localCacheWidth: 96,
                          placeholder: (_) =>
                              const TrackCoverPlaceholder(size: cover),
                        )
                      : const TrackCoverPlaceholder(size: cover),
                ),
                const SizedBox(width: coverGap),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodyMedium?.copyWith(
                          fontSize: 13,
                          height: 16 / 13,
                          color: scheme.onSurface,
                        ),
                      ),
                      Text(
                        track.artistName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodySmall?.copyWith(
                          fontSize: 11,
                          height: 14 / 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ReorderableDragStartListener(
                  enabled: widget.enabled,
                  index: index,
                  child: MouseRegion(
                    cursor: widget.enabled
                        ? SystemMouseCursors.grab
                        : MouseCursor.defer,
                    child: SizedBox.square(
                      key: ValueKey('collection-order-handle-${entry.key}'),
                      dimension: 28,
                      child: Icon(
                        CupertinoIcons.line_horizontal_3,
                        size: 17,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, CollectionTrackEntry entry, int index) {
    final track = entry.track;
    final size = context.tokens.coverCompact;
    return TrackCard(
      style: collectionTrackCardStyle(context),
      leadingArtwork: true,
      leadingWidth: size,
      leading: ClipRRect(
        borderRadius: context.tokens.borderRadiusThumb,
        child: track.coverUrl?.isNotEmpty == true
            ? LocalOrNetworkCoverImage(
                url: track.coverUrl!,
                width: size,
                height: size,
                networkCacheWidth: (size * 2).toInt(),
                placeholder: (_) => TrackCoverPlaceholder(size: size),
              )
            : TrackCoverPlaceholder(size: size),
      ),
      title: track.name,
      subtitle: Text(
        track.artistName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: DragHandleArea(
        enabled: widget.enabled,
        index: index,
        child: SizedBox.square(
          key: ValueKey('collection-order-handle-${entry.key}'),
          dimension: context.tokens.minTouchTarget,
          child: AppIcon.adaptive(
            Icons.drag_handle,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
