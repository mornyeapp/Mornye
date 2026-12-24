import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/screens/audiobooks/audiobook_screen.dart';
import 'package:mornye/screens/podcasts/podcast_show_screen.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';

final _log = AppLogger('PlayerKindActions');

/// The station [item] plays: the saved or recent one, else one made from
/// the item itself.
RadioStation playerStationOf(WidgetRef ref, MediaItem item) {
  final id = mediaCollectionOf(item) ?? item.id;
  return ref.read(playerStationProvider(id)) ??
      RadioStation(
        id: id,
        name: item.title,
        streamUrl: item.extras?['source']?.toString() ?? '',
        artUrl: item.artUri?.toString() ?? '',
      );
}

/// Adds the playing station to the listener's stations, or removes it.
Future<void> togglePlayerStationFavorite(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) async {
  try {
    await ref
        .read(radioProvider.notifier)
        .toggleFavorite(playerStationOf(ref, item));
  } catch (error) {
    _log.w('Could not change the saved station: $error');
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.snackbarError(context.friendlyError(error))),
    );
  }
}

/// Saves the place in the playing audiobook file as a bookmark.
Future<void> addPlayerBookmark(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) async {
  final bookId = mediaCollectionOf(item);
  if (bookId == null) return;
  final position = ref.read(playbackPositionProvider);
  final book = ref.read(audiobooksProvider).bookById(bookId);
  final part = book?.partForMediaId(item.id);
  var index = part == null ? -1 : book!.parts.indexOf(part);
  if (index < 0) index = (ref.read(playerBookPartProvider)?.part ?? 1) - 1;
  try {
    await ref
        .read(audiobooksProvider.notifier)
        .addBookmark(bookId, partIndex: index, position: position);
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(
        context.l10n.playerBookmarkAdded(formatPlayerClock(position.inSeconds)),
      ),
    );
  } catch (error) {
    _log.w('Could not add a bookmark: $error');
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.snackbarError(context.friendlyError(error))),
    );
  }
}

/// Marks the playing episode as played. Playback then finishes it as at
/// its end, so its own saves keep it marked and the queue moves on.
Future<void> markPlayerEpisodePlayed(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) async {
  final showId = mediaCollectionOf(item) ?? '';
  try {
    final episode = await ref
        .read(podcastRepositoryProvider)
        .findEpisode(item.id);
    if (episode != null) {
      // Below, for another device's episode too.
      await ref
          .read(podcastActionsProvider)
          .markPlayed(episode, true, movePlayer: false);
    } else {
      await ref
          .read(podcastProgressStoreProvider)
          .setFinished(
            mediaId: item.id,
            kind: MediaKind.episode,
            collectionId: showId,
            finished: true,
            duration: item.duration,
          );
    }
    final duration = item.duration;
    if (duration != null && duration > Duration.zero) {
      await ref.read(musicPlayerControllerProvider).seek(duration);
    }
    if (!context.mounted) return;
    showAppSnackBar(context, content: Text(context.l10n.playerMarkedPlayed));
  } catch (error) {
    _log.w('Could not mark the episode played: $error');
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.snackbarError(context.friendlyError(error))),
    );
  }
}

/// Opens the show of the playing episode.
Future<void> openPlayerShow(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) async {
  final showId = mediaCollectionOf(item);
  String? feedUrl;
  if (showId != null) {
    feedUrl = ref.read(podcastsProvider).byId(showId)?.show.feedUrl;
    if (feedUrl == null) {
      try {
        feedUrl =
            (await ref.read(podcastDatabaseProvider).show(showId))?.feedUrl;
      } catch (error) {
        _log.w('Could not read the show: $error');
      }
    }
  }
  if (!context.mounted) return;
  final link = feedUrl;
  if (link == null || link.isEmpty) {
    showAppSnackBar(context, content: Text(context.l10n.playerShowUnavailable));
    return;
  }
  pushViaPreferredNavigator(context, (_) => PodcastShowScreen(feedUrl: link));
}

/// Opens the audiobook of the playing file.
void openPlayerBook(BuildContext context, WidgetRef ref, MediaItem item) {
  final bookId = mediaCollectionOf(item);
  if (bookId == null || ref.read(audiobookProvider(bookId)) == null) {
    showAppSnackBar(context, content: Text(context.l10n.playerBookUnavailable));
    return;
  }
  pushViaPreferredNavigator(context, (_) => AudiobookScreen(bookId: bookId));
}
