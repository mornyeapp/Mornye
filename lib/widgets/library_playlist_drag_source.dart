import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';

/// The chip under the finger while songs are dragged onto a playlist: the
/// song's name, or how many songs when several are dragged.
class LibraryPlaylistDragChip extends StatelessWidget {
  const LibraryPlaylistDragChip({
    super.key,
    required this.trackName,
    this.count = 1,
    this.song,
    this.folded = false,
  });

  final String trackName;
  final int count;

  /// Shows its cover in place of the sign for a playlist.
  final Track? song;

  /// Leaves the cover alone, where the place under the finger speaks.
  final bool folded;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final song = this.song;
    final label = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 180),
      child: Text(
        count > 1 ? context.l10n.tracksCount(count) : trackName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        // Mornye's small body text is the secondary colour.
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
      ),
    );
    final fold = AppMotion.surface(context);
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(song == null ? 12 : 16),
      color: colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: song == null
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
            : const EdgeInsets.all(6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (song == null) ...[
              AppIcon(Icons.playlist_add, size: 18, color: colorScheme.primary),
              const SizedBox(width: 8),
              label,
            ] else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox.square(
                  dimension: 44,
                  child: PocketSongCover(song: song, side: 44),
                ),
              ),
              TweenAnimationBuilder(
                tween: Tween<double>(end: folded ? 0 : 1),
                duration: fold.duration,
                curve: fold.curve,
                builder: (context, open, label) => ClipRect(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: math.max(0, open),
                    child: label,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 12, end: 8),
                  child: label,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Owns the long press for both selection and playlist dragging. The card
/// inside must not register a competing onLongPress gesture while this is
/// [enabled].
class LibraryPlaylistDragSource<T extends Object> extends StatelessWidget {
  const LibraryPlaylistDragSource({
    super.key,
    required this.data,
    required this.onSelect,
    required this.onDragStarted,
    required this.onDragEnd,
    required this.feedbackBuilder,
    required this.child,
    this.enabled = true,
    this.onDragUpdate,
    this.overFinger = false,
  });

  /// False while the card inside takes the long press itself.
  final bool enabled;
  final T data;
  final VoidCallback onSelect;
  final VoidCallback onDragStarted;
  final VoidCallback onDragEnd;
  final ValueChanged<Offset>? onDragUpdate;
  final WidgetBuilder feedbackBuilder;

  /// Carries the feedback right over the finger, not where the row starts,
  /// and over the whole window rather than the page alone.
  final bool overFinger;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    onLongPress: enabled ? onSelect : null,
    child: LongPressDraggable<T>(
      data: data,
      maxSimultaneousDrags: enabled ? 1 : 0,
      hapticFeedbackOnStart: false,
      onDragStarted: () {
        onDragStarted();
        onSelect();
      },
      onDragUpdate: onDragUpdate == null
          ? null
          : (details) => onDragUpdate!(details.globalPosition),
      // Told even where the row has scrolled away by then.
      onDragCompleted: onDragEnd,
      onDraggableCanceled: (_, _) => onDragEnd(),
      rootOverlay: overFinger,
      dragAnchorStrategy: overFinger
          ? pointerDragAnchorStrategy
          : childDragAnchorStrategy,
      // Build after onSelect so the feedback reflects the selected batch.
      feedback: overFinger
          ? _OverFinger(child: Builder(builder: feedbackBuilder))
          : Builder(builder: feedbackBuilder),
      childWhenDragging: Opacity(opacity: 0.4, child: child),
      child: child,
    ),
  );
}

/// Draws its child centred over the finger, which is at its own corner, but
/// never past the edge of the window.
class _OverFinger extends SingleChildRenderObjectWidget {
  const _OverFinger({required super.child});

  static RenderBox _window(BuildContext context) =>
      Overlay.of(context).context.findRenderObject()! as RenderBox;

  @override
  _RenderOverFinger createRenderObject(BuildContext context) =>
      _RenderOverFinger(_window(context));

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderOverFinger renderObject,
  ) => renderObject.window = _window(context);
}

class _RenderOverFinger extends RenderProxyBox {
  _RenderOverFinger(this.window);

  RenderBox window;

  static const _margin = 8.0;

  Offset get _shift {
    final finger = localToGlobal(Offset.zero, ancestor: window);
    final most = window.size.width - size.width - _margin;
    return Offset(
          math.max(_margin, math.min(finger.dx - size.width / 2, most)),
          math.max(_margin, finger.dy - size.height * 1.3),
        ) -
        finger;
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      super.paint(context, offset + _shift);

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final shift = _shift;
    transform.translateByDouble(shift.dx, shift.dy, 0, 1);
  }
}
