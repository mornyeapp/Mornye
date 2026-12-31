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
/// which also knows the shows looked at but not followed. Resolved lazily so
/// cold start does not open the podcast database before an episode plays.
void installAppPodcastChapters(WidgetRef ref) => installPodcastChapters(
  resolveRepository: () => ref.read(podcastRepositoryProvider),
  resolveFetch: () => ref.read(podcastFetchProvider),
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

/// The podcast feed a shared or opened [link] names, else null: a `feed:`
/// or `pcast:` link, or an http(s) link whose path ends in `.rss`, `.xml`
/// or `/feed`, has a part named `rss`, or names an `.opml` file. A page of a
/// host such as `feeds.example.com` counts too. Stream and playlist links are
/// left alone; live radio is added on its own page.
String? podcastFeedLink(String link) {
  final text = link.trim();
  final uri = Uri.tryParse(text);
  if (uri == null) return null;
  if (uri.isScheme('feed') || uri.isScheme('pcast')) {
    // `feed:https://host/path` wraps a whole link; `feed://host/path` names
    // the host itself, over plain http as such links mean.
    final rest = text.substring(text.indexOf(':') + 1);
    final target = Uri.tryParse(rest.startsWith('//') ? 'http:$rest' : rest);
    if (target == null || !_isWebLink(target)) return null;
    return target.toString();
  }
  if (!_isWebLink(uri)) return null;
  var path = uri.path.toLowerCase();
  if (path.endsWith('/')) path = path.substring(0, path.length - 1);
  final last = path.substring(path.lastIndexOf('/') + 1);
  final names =
      path.endsWith('.rss') ||
      path.endsWith('.xml') ||
      path.endsWith('/feed') ||
      path.endsWith('.opml') ||
      // A file, such as an episode of the same host, is no feed.
      last.isNotEmpty &&
          !last.contains('.') &&
          (path.split('/').contains('rss') ||
              _feedHosts.contains(uri.host.toLowerCase().split('.').first));
  return names ? text : null;
}

const _feedHosts = {'feed', 'feeds', 'rss'};

bool _isWebLink(Uri uri) =>
    (uri.isScheme('http') || uri.isScheme('https')) && uri.host.isNotEmpty;

/// Notes stations and episodes a media browser (a car) starts in the app's
/// radio and podcast state while the app shell runs. Returns the undo.
void Function() noteBrowserStarts(WidgetRef ref) {
  final browser = ref.read(musicPlayerRuntimeProvider).browser;
  browser
    ..onStation = (station) async {
      ref.read(radioProvider.notifier).noteStation(station);
    }
    ..onEpisode = (episode) async {
      if (await ref
          .read(podcastRepositoryProvider)
          .markEpisodeSeen(episode.id)) {
        ref.read(podcastStoreRevisionProvider.notifier).bump();
      }
    };
  return () {
    browser
      ..onStation = null
      ..onEpisode = null;
  };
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
