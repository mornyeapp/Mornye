import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/services/audiobooks/audiobook_chapters.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/podcasts/podcast_chapters.dart';
import 'package:mornye/services/podcasts/podcast_repository.dart'
    show PodcastRepository;
import 'package:mornye/services/streaming/relay_stream_gateway.dart';

/// Lets a saved station, episode or audiobook file play before any of
/// their screens opened: the stream relay and both chapter readers. Called
/// before the playback session is restored.
void installMediaKindPlayback() {
  RelayStreamGateway.install();
  installAudiobookChapters();
  installPodcastChapters(repository: PodcastRepository());
}

/// Moves the episode chapter reader onto the app's own podcast repository,
/// which also knows the shows looked at but not followed.
void installAppPodcastChapters(WidgetRef ref) => installPodcastChapters(
  repository: ref.read(podcastRepositoryProvider),
  fetch: ref.read(podcastFetchProvider),
);

/// Tells which station the player moved to by itself, by Next or Previous
/// inside its queue. A station a new queue starts with was already noted
/// by whatever started that queue.
class StationMoves {
  StationMoves(this._noteStarted);

  final void Function(String stationId) _noteStarted;
  String? _station;
  int? _queue;

  void onItem(MediaItem? item, int queueGeneration) {
    final station = mediaKindOf(item) == MediaKind.radio
        ? mediaCollectionOf(item)
        : null;
    final moved =
        station != null && station != _station && queueGeneration == _queue;
    _station = station;
    _queue = queueGeneration;
    if (moved) _noteStarted(station);
  }
}

/// Records and reports each station reached with Next or Previous, for the
/// life of the app.
ProviderSubscription<AsyncValue<MediaItem?>> watchStationMoves(WidgetRef ref) {
  final moves = StationMoves(
    (id) => ref.read(radioProvider.notifier).noteStarted(id),
  );
  return ref.listenManual(localMediaItemProvider, (_, next) {
    final handler = ref.read(musicPlayerRuntimeProvider).handler;
    if (handler == null) return;
    moves.onItem(next.value, handler.queueGeneration);
  });
}
