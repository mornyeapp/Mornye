import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/extension_link_resolver.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/podcasts/podcast_database.dart';
import 'package:mornye/services/podcasts/podcast_directory.dart';
import 'package:mornye/services/podcasts/podcast_downloads.dart';
import 'package:mornye/services/podcasts/podcast_feed_parser.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/services/podcasts/podcast_opml.dart';
import 'package:mornye/services/podcasts/podcast_refresher.dart';
import 'package:mornye/services/podcasts/podcast_repository.dart';
import 'package:mornye/services/spoken_playables.dart';
import 'package:mornye/utils/file_access.dart' show fileExists;
import 'package:mornye/utils/logger.dart';

export 'package:mornye/services/podcasts/podcast_database.dart'
    show PodcastEpisodeRecord;
export 'package:mornye/services/podcasts/podcast_directory.dart'
    show PodcastSearchResult, PodcastDirectoryException, PodcastDirectoryError;
export 'package:mornye/services/podcasts/podcast_downloads.dart'
    show
        PodcastDownloadState,
        PodcastDownloadPhase,
        PodcastDownloadFailure,
        PodcastDownloadsSummary;
export 'package:mornye/services/podcasts/podcast_feed_parser.dart'
    show PodcastFeedException, PodcastFeedError;
export 'package:mornye/services/podcasts/podcast_models.dart';
export 'package:mornye/services/podcasts/podcast_repository.dart'
    show PodcastNewEpisode, PodcastRefreshResult;
export 'package:mornye/services/spoken_playables.dart' show episodePlayable;

final _log = AppLogger('Podcasts');

// Services. Tests and the integration step override these.

final podcastDatabaseProvider = Provider<PodcastDatabase>(
  (ref) => PodcastDatabase.instance,
);

final podcastProgressStoreProvider = Provider<MediaProgressStore>(
  (ref) => MediaProgressStore.instance,
);

/// How feeds and chapter files are fetched.
final podcastFetchProvider = Provider<PodcastFetch>(
  (ref) => httpPodcastFetch(),
);

/// The episode downloads, following the app's download network setting.
final podcastDownloadsProvider = Provider<PodcastDownloads>((ref) {
  final downloads = PodcastDownloads.instance;
  ref.listen<String>(
    settingsProvider.select((settings) => settings.downloadNetworkMode),
    (_, mode) => downloads.networkMode = mode,
    fireImmediately: true,
  );
  ref.listen<String>(
    settingsProvider.select((settings) => settings.podcastFolder),
    (_, folder) => downloads.folder = folder,
    fireImmediately: true,
  );
  unawaited(downloads.load());
  return downloads;
});

final podcastRepositoryProvider = Provider<PodcastRepository>(
  (ref) => PodcastRepository(
    fetch: ref.watch(podcastFetchProvider),
    database: ref.watch(podcastDatabaseProvider),
    downloads: ref.watch(podcastDownloadsProvider),
    progress: ref.watch(podcastProgressStoreProvider),
  ),
);

final podcastDirectoryProvider = Provider<PodcastDirectory>(
  (ref) => PodcastDirectory.instance,
);

/// The store country the directory searches: the device's region.
final podcastDirectoryCountryProvider = Provider<String>((ref) {
  final code = PlatformDispatcher.instance.locale.countryCode;
  return code == null || code.length != 2 ? 'us' : code.toLowerCase();
});

/// Posts the new episode notice.
final podcastNewEpisodeNoticeProvider =
    Provider<Future<void> Function(List<PodcastNewEpisode> episodes)>(
      (ref) => (episodes) {
        final feeds = {for (final found in episodes) found.show.feedUrl};
        return NotificationService().showNewEpisodes([
          for (final found in episodes)
            (showTitle: found.show.title, episodeTitle: found.episode.title),
        ], feedUrl: feeds.length == 1 ? feeds.single : null);
      },
    );

// Change signals.

/// Rises after each episode progress write.
final podcastProgressRevisionProvider = Provider<int>((ref) {
  final store = ref.watch(podcastProgressStoreProvider);
  void changed() {
    final change = store.lastChange;
    if (change != null &&
        change.kind != null &&
        change.kind != MediaKind.episode) {
      return;
    }
    ref.invalidateSelf();
  }

  store.revision.addListener(changed);
  ref.onDispose(() => store.revision.removeListener(changed));
  return store.revision.value;
});

/// Rises only when an episode's finished status may have changed, so periodic
/// position saves during playback do not reload show counts.
final _podcastFinishedRevisionProvider = Provider<int>((ref) {
  final store = ref.watch(podcastProgressStoreProvider);
  void changed() {
    final change = store.lastChange;
    if (change != null) {
      if (change.kind != null && change.kind != MediaKind.episode) return;
      if (!change.finishedChanged) return;
    }
    ref.invalidateSelf();
  }

  store.revision.addListener(changed);
  ref.onDispose(() => store.revision.removeListener(changed));
  return store.revision.value;
});

/// Rises after an episode progress write affecting [showId].
final _podcastShowProgressRevisionProvider = Provider.autoDispose
    .family<int, String>((ref, showId) {
      final store = ref.watch(podcastProgressStoreProvider);
      void changed() {
        final change = store.lastChange;
        if (change != null) {
          if (change.kind != null && change.kind != MediaKind.episode) return;
          if (change.collectionId != null && change.collectionId != showId) {
            return;
          }
        }
        ref.invalidateSelf();
      }

      store.revision.addListener(changed);
      ref.onDispose(() => store.revision.removeListener(changed));
      return store.revision.value;
    });

/// Rises when a download changes phase.
final podcastDownloadsRevisionProvider = Provider<int>((ref) {
  final changes = ref.watch(podcastDownloadsProvider).changes;
  void changed() => ref.invalidateSelf();
  changes.addListener(changed);
  ref.onDispose(() => changes.removeListener(changed));
  return changes.value;
});

/// Rises after the podcast store changes: a follow, a refresh, a seen mark.
final podcastStoreRevisionProvider =
    NotifierProvider<PodcastStoreRevision, int>(PodcastStoreRevision.new);

class PodcastStoreRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

// Followed shows.

/// A followed show with its counts.
@immutable
class PodcastShowSummary {
  const PodcastShowSummary({
    required this.show,
    this.episodes = 0,
    this.newEpisodes = 0,
    this.unplayed = 0,
  });

  final PodcastShow show;
  final int episodes;
  final int newEpisodes;

  /// Episodes not marked finished in the progress store.
  final int unplayed;

  String get id => show.id;
}

@immutable
class PodcastsState {
  const PodcastsState({
    this.shows = const [],
    this.isLoaded = false,
    this.isRefreshing = false,
  });

  /// Followed shows, the latest followed first.
  final List<PodcastShowSummary> shows;
  final bool isLoaded;
  final bool isRefreshing;

  PodcastShowSummary? byId(String showId) {
    for (final summary in shows) {
      if (summary.id == showId) return summary;
    }
    return null;
  }

  bool isFollowed(String showId) => byId(showId) != null;

  /// Whether a show with [feedUrl] is followed, by id or by stored link.
  bool isFollowedFeed(String feedUrl) =>
      isFollowed(podcastShowId(feedUrl)) ||
      shows.any((summary) => summary.show.feedUrl == feedUrl);

  PodcastsState copyWith({
    List<PodcastShowSummary>? shows,
    bool? isLoaded,
    bool? isRefreshing,
  }) => PodcastsState(
    shows: shows ?? this.shows,
    isLoaded: isLoaded ?? this.isLoaded,
    isRefreshing: isRefreshing ?? this.isRefreshing,
  );
}

/// What an OPML import did.
@immutable
class PodcastOpmlImportResult {
  const PodcastOpmlImportResult({
    this.added = const [],
    this.alreadyFollowed = 0,
    this.failed = const {},
  });

  final List<PodcastShow> added;
  final int alreadyFollowed;

  /// Feed link to why it could not be followed.
  final Map<String, PodcastFeedException> failed;
}

class PodcastsNotifier extends Notifier<PodcastsState> {
  late PodcastRepository _repository;
  late MediaProgressStore _progress;
  Future<void>? _reloading;
  bool _reloadAgain = false;
  Timer? _progressReload;

  PodcastDatabase get _database => _repository.database;

  @override
  PodcastsState build() {
    _repository = ref.watch(podcastRepositoryProvider);
    _progress = ref.watch(podcastProgressStoreProvider);
    // Show unplayed counts only change when an episode's finished state flips.
    ref.listen<int>(_podcastFinishedRevisionProvider, (_, _) {
      _progressReload?.cancel();
      _progressReload = Timer(const Duration(seconds: 2), () {
        if (ref.mounted) unawaited(reload());
      });
    });
    ref.onDispose(() => _progressReload?.cancel());
    unawaited(reload());
    return const PodcastsState();
  }

  /// Reads followed shows and their counts again. Calls during a reload
  /// run once more after it.
  Future<void> reload() {
    final running = _reloading;
    if (running != null) {
      _reloadAgain = true;
      return running;
    }
    return _reloading = _reloadLoop().whenComplete(() => _reloading = null);
  }

  Future<void> _reloadLoop() async {
    do {
      _reloadAgain = false;
      try {
        final shows = await _database.shows();
        final counts = await _database.counts();
        final finishedByShow = shows.isEmpty
            ? const <String, int>{}
            : await _progress.finishedCountsByCollection(
                kind: MediaKind.episode,
              );
        final summaries = <PodcastShowSummary>[];
        for (final show in shows) {
          final count = counts[show.id] ?? const PodcastShowCounts();
          final finished = finishedByShow[show.id] ?? 0;
          summaries.add(
            PodcastShowSummary(
              show: show,
              episodes: count.episodes,
              newEpisodes: count.newEpisodes,
              unplayed: (count.episodes - finished).clamp(0, count.episodes),
            ),
          );
        }
        if (!ref.mounted) return;
        state = state.copyWith(
          shows: List.unmodifiable(summaries),
          isLoaded: true,
        );
      } catch (error, stack) {
        _log.e('Failed to load podcasts', error, stack);
        if (ref.mounted) state = state.copyWith(isLoaded: true);
      }
    } while (_reloadAgain && ref.mounted);
  }

  void _changed() {
    if (!ref.mounted) return;
    ref.read(podcastStoreRevisionProvider.notifier).bump();
  }

  /// Follows the show [input] names: a feed link or a page naming one.
  Future<PodcastShow> follow(String input) async {
    final show = await _repository.subscribe(input);
    _changed();
    await reload();
    return show;
  }

  /// Follows a show already previewed, without fetching it again.
  Future<PodcastShow> followFeed(PodcastFeed feed) async {
    final show = await _repository.subscribeFeed(feed);
    _changed();
    await reload();
    return show;
  }

  /// A shared episode can be newer than a subscription's last refresh.
  /// Reuse its RSS entry so it can be downloaded without fetching the feed twice.
  Future<void> _includeLinkedEpisode(PodcastEpisode episode) async {
    final show = await _database.show(episode.showId);
    if (show == null || await _database.episode(episode.id) != null) return;
    await _database.saveFeed(show, [episode], markNew: false);
    _changed();
    await reload();
  }

  /// Stops following [showId] and deletes its downloads and progress.
  Future<void> unfollow(String showId) async {
    await _repository.unsubscribe(showId);
    _changed();
    await reload();
  }

  /// Refreshes one followed show. Returns the episodes it added.
  Future<List<PodcastEpisode>> refresh(String showId) async {
    final show = await _database.show(showId);
    if (show == null) return const [];
    final added = await _repository.refresh(show);
    _changed();
    await reload();
    return added;
  }

  /// Refreshes every followed show.
  Future<PodcastRefreshResult> refreshAll() async {
    if (ref.mounted) state = state.copyWith(isRefreshing: true);
    try {
      final result = await _repository.refreshAll();
      _changed();
      await reload();
      return result;
    } finally {
      if (ref.mounted) state = state.copyWith(isRefreshing: false);
    }
  }

  /// Clears the new marks of [showId], as when its page opens.
  Future<void> markShowSeen(String showId) async {
    if (await _repository.markShowSeen(showId)) {
      _changed();
      await reload();
    }
  }

  /// Follows every feed of an OPML file, at most four fetched at a time.
  Future<PodcastOpmlImportResult> importOpml(Uint8List bytes) async {
    final entries = parsePodcastOpml(bytes);
    final added = <PodcastShow>[];
    final failed = <String, PodcastFeedException>{};
    var already = 0;
    var next = 0;
    Future<void> worker() async {
      while (next < entries.length) {
        final entry = entries[next++];
        try {
          if (await _repository.followedShowFor(entry.feedUrl) != null) {
            already++;
            continue;
          }
          added.add(await _repository.subscribe(entry.feedUrl));
        } on PodcastFeedException catch (error) {
          failed[entry.feedUrl] = error;
        } on Exception catch (error) {
          failed[entry.feedUrl] = PodcastFeedException(
            PodcastFeedError.network,
            detail: error.runtimeType.toString(),
          );
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < 4 && i < entries.length; i++) worker(),
    ]);
    _changed();
    await reload();
    return PodcastOpmlImportResult(
      added: added,
      alreadyFollowed: already,
      failed: failed,
    );
  }

  /// An OPML file of the followed shows.
  Future<String> exportOpml() async =>
      buildPodcastOpml(await _database.shows());

  /// The followed shows for the app's backup.
  Future<Map<String, Object?>> exportJson() => _repository.exportJson();

  /// Follows the shows of a backup. Returns how many were added; their
  /// episodes arrive with the next refresh.
  Future<int> restoreFromBackup(Object? json) async {
    final added = await _repository.restoreFromBackup(json);
    if (added > 0) {
      _changed();
      await reload();
    }
    return added;
  }
}

final podcastsProvider = NotifierProvider<PodcastsNotifier, PodcastsState>(
  PodcastsNotifier.new,
);

/// One followed show and its counts, or null.
final podcastShowProvider = Provider.autoDispose
    .family<PodcastShowSummary?, String>(
      (ref, showId) =>
          ref.watch(podcastsProvider.select((state) => state.byId(showId))),
    );

// Episodes.

/// An episode with what the app knows about it.
@immutable
class PodcastEpisodeView {
  const PodcastEpisodeView({
    required this.episode,
    required this.show,
    this.isNew = false,
    this.progress,
    this.downloadedPath,
  });

  final PodcastEpisode episode;
  final PodcastShow show;
  final bool isNew;

  /// Null until it was played or marked.
  final MediaProgress? progress;
  final String? downloadedPath;

  String get id => episode.id;
  bool get isPlayed => progress?.finished ?? false;
  bool get isInProgress =>
      progress != null && !progress!.finished && progress!.started;
  bool get isDownloaded => downloadedPath != null;
}

enum PodcastEpisodeSort { newest, oldest }

enum PodcastEpisodeFilter { all, unplayed, downloaded }

/// Which episodes of a show to list and in what order.
@immutable
class PodcastEpisodesQuery {
  const PodcastEpisodesQuery(
    this.showId, {
    this.sort = PodcastEpisodeSort.newest,
    this.filter = PodcastEpisodeFilter.all,
  });

  final String showId;
  final PodcastEpisodeSort sort;
  final PodcastEpisodeFilter filter;

  @override
  bool operator ==(Object other) =>
      other is PodcastEpisodesQuery &&
      other.showId == showId &&
      other.sort == sort &&
      other.filter == filter;

  @override
  int get hashCode => Object.hash(showId, sort, filter);
}

String? _downloadedPath(
  PodcastDownloads downloads,
  PodcastEpisodeRecord record,
) {
  final state = downloads.current(record.id);
  if (state.phase == PodcastDownloadPhase.done) return state.path;
  if (state.phase != PodcastDownloadPhase.none) return null;
  return record.downloadState == 'done' ? record.downloadedPath : null;
}

/// The feed rows for an open show. Playback position is stored separately.
final podcastEpisodeRecordsProvider = FutureProvider.autoDispose
    .family<({PodcastShow show, List<PodcastEpisodeRecord> records})?, String>((
      ref,
      showId,
    ) async {
      ref.watch(podcastStoreRevisionProvider);
      ref.watch(podcastDownloadsRevisionProvider);
      final database = ref.watch(podcastDatabaseProvider);
      final show = await database.show(showId);
      if (show == null) return null;
      return (show: show, records: await database.episodesOf(showId));
    });

/// Every stored episode of a followed show, newest first, with progress
/// and downloads merged in.
final podcastEpisodesProvider = FutureProvider.autoDispose
    .family<List<PodcastEpisodeView>, String>((ref, showId) async {
      ref.watch(_podcastShowProgressRevisionProvider(showId));
      final downloads = ref.watch(podcastDownloadsProvider);
      final store = ref.watch(podcastProgressStoreProvider);
      final feed = await ref.watch(
        podcastEpisodeRecordsProvider(showId).future,
      );
      if (feed == null) return const [];
      final progress = await store.forCollection(showId);
      return List.unmodifiable([
        for (final record in feed.records)
          PodcastEpisodeView(
            episode: record.episode,
            show: feed.show,
            isNew: record.isNew,
            progress: progress[record.id],
            downloadedPath: _downloadedPath(downloads, record),
          ),
      ]);
    });

/// A show's episodes sorted and filtered as [PodcastEpisodesQuery] asks.
final podcastEpisodeListProvider = FutureProvider.autoDispose
    .family<List<PodcastEpisodeView>, PodcastEpisodesQuery>((ref, query) async {
      final all = await ref.watch(podcastEpisodesProvider(query.showId).future);
      final kept = switch (query.filter) {
        PodcastEpisodeFilter.all => all,
        PodcastEpisodeFilter.unplayed => [
          for (final view in all)
            if (!view.isPlayed) view,
        ],
        PodcastEpisodeFilter.downloaded => [
          for (final view in all)
            if (view.isDownloaded) view,
        ],
      };
      return query.sort == PodcastEpisodeSort.newest
          ? kept
          : List.unmodifiable(kept.reversed);
    });

/// The requested show or episode can only be opened on its public page.
class PodcastShowWithoutFeed extends PodcastFeedException {
  const PodcastShowWithoutFeed(
    this.title,
    this.page, {
    this.episodeMissing = false,
  }) : super(PodcastFeedError.notAFeed);
  final String title;
  final Uri page;
  final bool episodeMissing;
}

/// A show that is not followed, fetched without saving it.
final podcastPreviewProvider = FutureProvider.autoDispose
    .family<PodcastFeed, String>(
      (ref, input) async {
        final repository = ref.watch(podcastRepositoryProvider);
        Map<String, dynamic>? result;
        try {
          if (await PlatformBridge.findURLHandler(input) != null) {
            result = await PlatformBridge.handleURLWithExtension(input);
          }
        } on MissingPluginException {
          return repository.preview(input);
        } on PlatformException catch (extensionError) {
          // A music handler may claim a URL that already serves a working feed.
          try {
            return await repository.preview(input);
          } on PodcastFeedException catch (feedError) {
            if (feedError.kind == PodcastFeedError.notAFeed) {
              throw extensionError;
            }
            rethrow;
          }
        }
        final url = ExtensionLinkResolver.podcastUrl(result);
        if (url != null && result?['type'] == 'podcast_website') {
          final title = result?['name'] as String?;
          throw PodcastShowWithoutFeed(
            title == null || title.isEmpty ? url : title,
            Uri.parse(url),
          );
        }
        if (url == null || result?['type'] != 'podcast_episode') {
          return repository.preview(url ?? input);
        }
        final title = result!['name'] as String;
        final page =
            ExtensionLinkResolver.webUrl(result['episode_url']) ??
            ExtensionLinkResolver.webUrl(input);
        final date = result['episode_date'];
        final published = date is String ? DateTime.tryParse(date) : null;
        // A newly shared episode may be newer than the cached preview.
        PodcastFeed? linked;
        try {
          final feed = await repository.preview(url, useCache: false);
          linked = feed.forEpisode(title, published: published);
        } on PodcastFeedException catch (error) {
          if (page == null ||
              (error.kind != PodcastFeedError.noEpisodes &&
                  error.kind != PodcastFeedError.notAFeed)) {
            rethrow;
          }
        }
        if (linked == null) {
          if (page == null) {
            throw const PodcastFeedException(PodcastFeedError.notAFeed);
          }
          throw PodcastShowWithoutFeed(title, page, episodeMissing: true);
        }
        if (ref.mounted) {
          await ref
              .read(podcastsProvider.notifier)
              ._includeLinkedEpisode(linked.linkedEpisode!);
        }
        return linked;
      },
      retry: (count, error) => error is PodcastShowWithoutFeed
          ? null
          : ProviderContainer.defaultRetry(count, error),
    );

Future<List<PodcastEpisodeView>> _views(
  Ref ref,
  List<PodcastEpisodeRecord> records,
) async {
  if (records.isEmpty) return const [];
  final database = ref.read(podcastDatabaseProvider);
  final downloads = ref.read(podcastDownloadsProvider);
  final progressStore = ref.read(podcastProgressStoreProvider);
  final shows = {for (final show in await database.shows()) show.id: show};
  final progress = await progressStore.forCollections([
    for (final record in records)
      if (shows.containsKey(record.episode.showId)) record.episode.showId,
  ]);
  final views = <PodcastEpisodeView>[];
  for (final record in records) {
    final show = shows[record.episode.showId];
    if (show == null) continue;
    final ofShow = progress[show.id] ?? const <String, MediaProgress>{};
    views.add(
      PodcastEpisodeView(
        episode: record.episode,
        show: show,
        isNew: record.isNew,
        progress: ofShow[record.id],
        downloadedPath: _downloadedPath(downloads, record),
      ),
    );
  }
  return List.unmodifiable(views);
}

/// The newest episodes across followed shows.
final podcastLatestProvider =
    FutureProvider.autoDispose<List<PodcastEpisodeView>>((ref) async {
      ref.watch(podcastStoreRevisionProvider);
      ref.watch(podcastProgressRevisionProvider);
      ref.watch(podcastDownloadsRevisionProvider);
      final records = await ref.watch(podcastDatabaseProvider).latest();
      return _views(ref, records);
    });

/// Episodes started and not finished, the latest played first.
final podcastInProgressProvider =
    FutureProvider.autoDispose<List<PodcastEpisodeView>>((ref) async {
      ref.watch(podcastStoreRevisionProvider);
      ref.watch(podcastProgressRevisionProvider);
      ref.watch(podcastDownloadsRevisionProvider);
      final unfinished = await ref
          .watch(podcastProgressStoreProvider)
          .unfinished(kind: MediaKind.episode);
      final records = await ref.watch(podcastDatabaseProvider).episodesByIds([
        for (final progress in unfinished) progress.mediaId,
      ]);
      return _views(ref, records);
    });

// Directory.

/// Shows matching a search term in the directory.
final podcastSearchProvider = FutureProvider.autoDispose
    .family<List<PodcastSearchResult>, String>((ref, term) {
      if (term.trim().isEmpty) return const [];
      return ref
          .watch(podcastDirectoryProvider)
          .search(term, country: ref.watch(podcastDirectoryCountryProvider));
    });

/// The top shows of the device's region, optionally of one genre id.
final podcastChartProvider = FutureProvider.autoDispose
    .family<List<PodcastSearchResult>, String?>(
      (ref, genreId) => ref
          .watch(podcastDirectoryProvider)
          .topChart(
            country: ref.watch(podcastDirectoryCountryProvider),
            genreId: genreId,
          ),
    );

// Downloads.

/// The download of one episode.
final podcastDownloadStateProvider = Provider.autoDispose
    .family<PodcastDownloadState, String>((ref, episodeId) {
      final listenable = ref.watch(podcastDownloadsProvider).stateOf(episodeId);
      void changed() => ref.invalidateSelf();
      listenable.addListener(changed);
      ref.onDispose(() => listenable.removeListener(changed));
      return listenable.value;
    });

/// All episode downloads together.
final podcastDownloadsSummaryProvider =
    Provider.autoDispose<PodcastDownloadsSummary>((ref) {
      final listenable = ref.watch(podcastDownloadsProvider).summary;
      void changed() => ref.invalidateSelf();
      listenable.addListener(changed);
      ref.onDispose(() => listenable.removeListener(changed));
      return listenable.value;
    });

/// Bytes the episode downloads take on disk.
final podcastDownloadsSizeProvider = FutureProvider.autoDispose<int>((ref) {
  ref.watch(podcastDownloadsRevisionProvider);
  return ref.watch(podcastDownloadsProvider).sizeOnDisk();
});

// Refresh in the background.

/// Refreshes followed shows after startup, on resume and every few hours.
/// The shell calls `checkAfterStartup()` and `checkOnResume()`.
final podcastRefresherProvider = Provider<PodcastRefresher>((ref) {
  final downloads = ref.watch(podcastDownloadsProvider);
  final refresher = PodcastRefresher(
    refreshAll: () => ref.read(podcastsProvider.notifier).refreshAll(),
    settings: () {
      final settings = ref.read(settingsProvider);
      return (
        autoRefresh: settings.podcastAutoRefresh,
        newEpisodeNotice: settings.podcastNewEpisodeNotice,
        autoDownload: settings.podcastAutoDownload,
        removePlayedDownloads: settings.podcastRemovePlayedDownloads,
      );
    },
    notify: (episodes) => ref.read(podcastNewEpisodeNoticeProvider)(episodes),
    download: (episodes) async {
      for (final found in newestPerShow(episodes, perShow: 3)) {
        await downloads.enqueue(found.episode);
      }
    },
    removePlayed: () async {
      await downloads.load();
      await downloads.removePlayed();
    },
  );
  ref.onDispose(refresher.dispose);
  return refresher;
});

/// The newest [perShow] of [episodes] of each show, so a feed that
/// republishes its backlog does not fill the disk.
List<PodcastNewEpisode> newestPerShow(
  List<PodcastNewEpisode> episodes, {
  required int perShow,
}) {
  final byShow = <String, List<PodcastNewEpisode>>{};
  for (final found in episodes) {
    (byShow[found.show.id] ??= []).add(found);
  }
  final kept = <PodcastNewEpisode>[];
  for (final list in byShow.values) {
    list.sort((a, b) {
      final da = a.episode.published;
      final db = b.episode.published;
      if (da == null || db == null) return 0;
      return db.compareTo(da);
    });
    kept.addAll(list.take(perShow));
  }
  return kept;
}

// Playing and marking.

class PodcastActions {
  PodcastActions(this._ref);

  final Ref _ref;

  PodcastRepository get _repository => _ref.read(podcastRepositoryProvider);
  PodcastDownloads get _downloads => _ref.read(podcastDownloadsProvider);
  MediaProgressStore get _progress => _ref.read(podcastProgressStoreProvider);

  Future<Map<String, String>> _existingDownloadedPaths(
    String showId,
    List<PodcastEpisode> items,
  ) async {
    await _downloads.load();
    final dbPaths = await _repository.database.downloadedPathsOfShow(showId);
    final candidates = <String, String>{};
    for (final item in items) {
      final state = _downloads.current(item.id);
      final path = state.phase == PodcastDownloadPhase.done
          ? state.path
          : (state.phase == PodcastDownloadPhase.none
                ? dbPaths[item.id]
                : null);
      if (path != null && path.isNotEmpty) {
        candidates[item.id] = path;
      }
    }
    if (candidates.isEmpty) return const {};
    final entries = candidates.entries.toList(growable: false);
    final exists = await Future.wait([
      for (final entry in entries) fileExists(entry.value),
    ]);
    return {
      for (var i = 0; i < entries.length; i++)
        if (exists[i]) entries[i].key: entries[i].value,
    };
  }

  /// The downloaded file of the episode [id] on disk, even while the player
  /// still streams it from before the download.
  Future<String?> downloadedPath(String id) async {
    final record = await _repository.database.episode(id);
    if (record == null) return null;
    final paths = await _existingDownloadedPaths(record.episode.showId, [
      record.episode,
    ]);
    return paths[id];
  }

  /// Plays [episode] of [show]; with [queue], plays on through it in its
  /// order. The player resumes each where it stopped; [position] is an
  /// explicit start for [episode] (a chapter, or zero to start over).
  Future<void> playEpisode(
    PodcastEpisode episode,
    PodcastShow show, {
    List<PodcastEpisode>? queue,
    Duration? position,
  }) async {
    final items = queue == null || queue.isEmpty ? [episode] : queue;
    var index = items.indexWhere((item) => item.id == episode.id);
    final list = index < 0 ? [episode, ...items] : items;
    if (index < 0) index = 0;
    final downloadedPaths = await _existingDownloadedPaths(show.id, list);
    final playables = <PlayableMedia>[
      for (final item in list)
        episodePlayable(item, show, downloadedPath: downloadedPaths[item.id]),
    ];
    await _ref
        .read(musicPlayerControllerProvider)
        .playAll(playables, initialIndex: index, initialPosition: position);
    if (await _repository.markEpisodeSeen(episode.id)) {
      _ref.read(podcastStoreRevisionProvider.notifier).bump();
    }
  }

  /// Marks [episode] heard or not heard. The player follows when it has the
  /// episode loaded, unless [movePlayer] is false.
  Future<void> markPlayed(
    PodcastEpisode episode,
    bool played, {
    bool movePlayer = true,
  }) async {
    if (movePlayer) {
      await _ref.read(musicPlayerControllerProvider).followMark({
        episode.id,
      }, finished: played);
    }
    await _progress.setFinished(
      mediaId: episode.id,
      kind: MediaKind.episode,
      collectionId: episode.showId,
      finished: played,
      duration: episode.duration,
    );
    if (played && await _repository.markEpisodeSeen(episode.id)) {
      _ref.read(podcastStoreRevisionProvider.notifier).bump();
    }
  }

  /// Marks every stored episode of [showId] heard.
  Future<void> markAllPlayed(String showId) async {
    final records = await _repository.database.episodesOf(showId);
    final progress = await _progress.forCollection(showId);
    final unplayed = [
      for (final record in records)
        if (!(progress[record.id]?.finished ?? false))
          (mediaId: record.id, duration: record.episode.duration),
    ];
    if (unplayed.isNotEmpty) {
      await _ref
          .read(musicPlayerControllerProvider)
          .followMark(
            {for (final item in unplayed) item.mediaId},
            finished: true,
            pause: true,
          );
      await _progress.setFinishedBatch(
        items: unplayed,
        kind: MediaKind.episode,
        collectionId: showId,
        finished: true,
      );
    }
    if (await _repository.markShowSeen(showId)) {
      _ref.read(podcastStoreRevisionProvider.notifier).bump();
    }
  }

  Future<void> download(PodcastEpisode episode) => _downloads.enqueue(episode);

  Future<void> cancel(String episodeId) => _downloads.cancel(episodeId);

  Future<void> removeDownload(PodcastEpisode episode) =>
      _downloads.remove(episode);
}

final podcastActionsProvider = Provider<PodcastActions>(PodcastActions.new);

/// Plays [episode] of [show], like [PodcastActions.playEpisode].
Future<void> playEpisode(
  WidgetRef ref,
  PodcastEpisode episode,
  PodcastShow show, {
  List<PodcastEpisode>? queue,
  Duration? position,
}) => ref
    .read(podcastActionsProvider)
    .playEpisode(episode, show, queue: queue, position: position);
