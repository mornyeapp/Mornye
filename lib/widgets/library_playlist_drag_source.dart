import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/widgets/app_icon.dart';

/// The chip under the finger while songs are dragged onto a playlist: the
/// song's name, or how many songs when several are dragged.
class LibraryPlaylistDragChip extends StatelessWidget {
  const LibraryPlaylistDragChip({
    super.key,
    required this.trackName,
    this.count = 1,
  });

  final String trackName;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      color: colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(Icons.playlist_add, size: 18, color: colorScheme.primary),
            const SizedBox(width: 8),
            ConstrainedBox(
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
            ),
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
  });

  /// False while the card inside takes the long press itself.
  final bool enabled;
  final T data;
  final VoidCallback onSelect;
  final VoidCallback onDragStarted;
  final VoidCallback onDragEnd;
  final WidgetBuilder feedbackBuilder;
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
      onDragEnd: (_) => onDragEnd(),
      // Build after onSelect so the feedback reflects the selected batch.
      feedback: Builder(builder: feedbackBuilder),
      childWhenDragging: Opacity(opacity: 0.4, child: child),
      child: child,
    ),
  );
}
