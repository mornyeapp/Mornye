import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction;
import 'package:mornye/widgets/queue_actions.dart';
import 'package:mornye/widgets/queue_save_playlist.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/song_menu/menu_kind.dart';
import 'package:mornye/widgets/song_menu/song_menu_sheet.dart';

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
      materialRefreshedLayout(context)
      ? Builder(
          builder: (button) => AppIconButton(
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            icon: AppIcon(Icons.more_vert, color: color),
            onPressed: () => _showMenu(button, ref, _covers()),
          ),
        )
      : AppMenuButton<QueueAction>(
          tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
          icon: AppIcon(Icons.more_vert, color: color),
          items: items,
          onSelected: (action) => _run(context, ref, action),
        );

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    QueueAction action,
  ) async {
    final controller = ref.read(musicPlayerControllerProvider);
    final settings = ref.read(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    switch (action) {
      case QueueAction.savePlaylist:
        await saveQueueAsPlaylist(context, ref);
      case QueueAction.clear:
        clearUpNext(context, controller, upcoming);
      case QueueAction.previous:
        goToPreviousQueue(context, controller);
      case QueueAction.lock:
        notifier.setQueueLocked(!settings.queueLocked);
      case QueueAction.autoplay:
        notifier.setAutoplay(!settings.autoplay);
      case QueueAction.shuffleLibrary:
        shuffleLibraryQueue(context, controller, onShuffled: onLibraryShuffled);
    }
  }

  /// Keep the three covers for this opening while the switches change.
  List<String> _covers() {
    final unique = <String>{};
    for (final item in upcoming) {
      final art = item.artUri?.toString();
      if (art != null) unique.add(art);
      if (unique.length == 3) break;
    }
    return unique.toList(growable: false);
  }

  /// Material's menu: Lock and Autoplay change in place and show how they
  /// stand.
  Future<void> _showMenu(
    BuildContext context,
    WidgetRef ref,
    List<String> arts,
  ) => showSongMenu(
    context,
    lifts: false,
    menu: (sheet, sheetRef) {
      final l10n = sheet.l10n;
      final (:locked, :autoplay) = sheetRef.watch(
        settingsProvider.select(
          (s) => (locked: s.queueLocked, autoplay: s.autoplay),
        ),
      );
      return SongMenu(
        subject: MenuSubject(
          title: l10n.nowPlayingUpNext,
          subtitle: l10n.tracksCount(upcoming.length),
          arts: arts,
          icon: Icons.queue_music,
        ),
        groups: [
          for (final item in items)
            [
              () {
                final on = switch (item.value) {
                  QueueAction.lock => locked,
                  QueueAction.autoplay => autoplay,
                  _ => null,
                };
                return ContextMenuAction(
                  icon: switch (item.value) {
                    QueueAction.savePlaylist => Icons.playlist_add,
                    QueueAction.clear => Icons.playlist_remove,
                    QueueAction.previous => Icons.history,
                    QueueAction.lock => locked ? Icons.lock : Icons.lock_open,
                    QueueAction.autoplay => Icons.all_inclusive,
                    QueueAction.shuffleLibrary => Icons.shuffle,
                  },
                  label: item.label,
                  kind: switch (item.value) {
                    QueueAction.savePlaylist => MenuKind.keep,
                    QueueAction.previous => MenuKind.previousQueue,
                    QueueAction.shuffleLibrary => MenuKind.shuffle,
                    QueueAction.lock || QueueAction.autoplay => MenuKind.value,
                    QueueAction.clear => null,
                  },
                  value: on == null
                      ? null
                      : on
                      ? l10n.audioInfoOn
                      : l10n.audioInfoOff,
                  checked: on ?? false,
                  stays: on != null,
                  hosted: item.value == QueueAction.savePlaylist,
                  destructive: item.value == QueueAction.clear,
                  onSelected: () => _run(context, ref, item.value),
                );
              }(),
            ],
        ],
      );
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
