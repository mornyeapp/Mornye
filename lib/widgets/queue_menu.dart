import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/queue_actions.dart';
import 'package:mornye/widgets/queue_save_playlist.dart';

enum QueueAction {
  savePlaylist,
  clear,
  previous,
  lock,
  autoplay,
  shuffleLibrary,
}

/// What a More menu offers for the whole queue: saving it, emptying what
/// comes next and going back to the queue played before.
List<AppMenuItem<QueueAction>> queueMenuItems(
  BuildContext context,
  WidgetRef ref, {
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
        value: QueueAction.savePlaylist,
        label: l10n.queueSaveAsPlaylist,
        leading: const Icon(Icons.playlist_add),
      ),
    if (upcoming.isNotEmpty)
      AppMenuItem(
        value: QueueAction.clear,
        label: l10n.queueClear,
        leading: const Icon(Icons.playlist_remove),
      ),
    if (previous)
      AppMenuItem(
        value: QueueAction.previous,
        label: l10n.queuePrevious,
        leading: const Icon(Icons.history),
      ),
  ];
}

/// The phone's one More menu of the queue: its own actions, Lock checked
/// while on, Autoplay with [autoplay] where the page has no switch for it,
/// and Shuffle library.
List<AppMenuItem<QueueAction>> queuePhoneMenuItems(
  BuildContext context,
  WidgetRef ref, {
  required bool songs,
  required bool locked,
  required bool hasQueue,
  required List<MediaItem> upcoming,
  bool? autoplay,
}) {
  final l10n = context.l10n;
  return [
    ...queueMenuItems(
      context,
      ref,
      songs: songs,
      hasQueue: hasQueue,
      upcoming: upcoming,
    ),
    AppMenuItem(
      value: QueueAction.lock,
      label: l10n.queueLock,
      leading: Icon(locked ? Icons.lock : Icons.lock_open),
      selected: locked,
    ),
    if (songs && autoplay != null)
      AppMenuItem(
        value: QueueAction.autoplay,
        label: l10n.queueAutoplay,
        leading: const Icon(Icons.all_inclusive),
        selected: autoplay,
      ),
    AppMenuItem(
      value: QueueAction.shuffleLibrary,
      label: l10n.nowPlayingShuffleLibrary,
      leading: const Icon(Icons.shuffle),
    ),
  ];
}

/// The button that opens [items].
class QueueMenuButton extends ConsumerWidget {
  const QueueMenuButton({
    super.key = const ValueKey('queue-more'),
    required this.items,
    required this.upcoming,
    required this.color,
    this.onLibraryShuffled,
  });

  final List<AppMenuItem<QueueAction>> items;

  /// What Clear takes away.
  final List<MediaItem> upcoming;
  final Color color;
  final VoidCallback? onLibraryShuffled;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      AppMenuButton<QueueAction>(
        tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
        icon: AppIcon(Icons.more_vert, color: color),
        items: items,
        onSelected: (action) {
          final controller = ref.read(musicPlayerControllerProvider);
          final settings = ref.read(settingsProvider);
          final notifier = ref.read(settingsProvider.notifier);
          switch (action) {
            case QueueAction.savePlaylist:
              saveQueueAsPlaylist(context, ref);
            case QueueAction.clear:
              clearUpNext(context, controller, upcoming);
            case QueueAction.previous:
              goToPreviousQueue(context, controller);
            case QueueAction.lock:
              notifier.setQueueLocked(!settings.queueLocked);
            case QueueAction.autoplay:
              notifier.setAutoplay(!settings.autoplay);
            case QueueAction.shuffleLibrary:
              shuffleLibraryQueue(
                context,
                controller,
                onShuffled: onLibraryShuffled,
              );
          }
        },
      );
}

/// Plays the whole Library in a random order, and says why when it cannot.
Future<void> shuffleLibraryQueue(
  BuildContext context,
  MusicPlayerController controller, {
  VoidCallback? onShuffled,
}) async {
  try {
    if (!await controller.shuffleLibrary()) {
      if (!context.mounted) return;
      showAppSnackBar(
        context,
        content: Text(context.l10n.nowPlayingLibraryEmpty),
      );
      return;
    }
    if (context.mounted) onShuffled?.call();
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
