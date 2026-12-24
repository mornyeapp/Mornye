import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/podcast_episode_sort_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/screens/podcasts/podcast_show_screen.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _show = PodcastShow(
  id: 'podcast:example',
  feedUrl: 'https://example.com/feed.xml',
  title: 'Example show',
);
const _story = PodcastShow(
  id: 'podcast:story',
  feedUrl: 'https://example.com/story.xml',
  title: 'Example story',
  serial: true,
);

PodcastEpisodeView _view(int n, {int? finishedAt, int? startedAt}) {
  final at = finishedAt ?? startedAt;
  return PodcastEpisodeView(
    episode: PodcastEpisode(
      id: 'podcast:story:$n',
      showId: _story.id,
      guid: '$n',
      title: 'Episode $n',
      audioUrl: 'https://example.com/$n.mp3',
    ),
    show: _story,
    progress: at == null
        ? null
        : MediaProgress(
            mediaId: 'podcast:story:$n',
            kind: MediaKind.episode,
            collectionId: _story.id,
            position: const Duration(minutes: 5),
            duration: const Duration(minutes: 30),
            finished: finishedAt != null,
            updatedAt: DateTime(2026, 1, at),
          ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer container() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container;
  }

  test('Play follows the order of the page', () {
    String? target(List<PodcastEpisodeView> all, PodcastEpisodeSort sort) =>
        podcastPlayTarget(all, sort: sort)?.episode.title;
    const newest = PodcastEpisodeSort.newest;
    const oldest = PodcastEpisodeSort.oldest;

    final untouched = [_view(3), _view(2), _view(1)];
    expect(target(untouched, newest), 'Episode 3');
    expect(target(untouched, oldest), 'Episode 1');

    // Joined at the second episode: the next one is the third.
    final joined = [_view(4), _view(3), _view(2, finishedAt: 1), _view(1)];
    expect(target(joined, oldest), 'Episode 3');
    expect(target(joined, newest), 'Episode 4');

    // At the end, what was skipped is left.
    final end = [_view(3, finishedAt: 2), _view(2, finishedAt: 1), _view(1)];
    expect(target(end, oldest), 'Episode 1');

    // The one in progress comes first either way.
    final started = [_view(3), _view(2, startedAt: 3), _view(1, finishedAt: 1)];
    expect(target(started, oldest), 'Episode 2');
    expect(target(started, newest), 'Episode 2');

    final done = [_view(2, finishedAt: 2), _view(1, finishedAt: 1)];
    expect(target(done, oldest), 'Episode 1');
    expect(target(const [], oldest), isNull);
  });

  test('a show keeps the order chosen for it', () async {
    expect(podcastOwnSort(_show), PodcastEpisodeSort.newest);
    expect(podcastOwnSort(_story), PodcastEpisodeSort.oldest);

    final first = container();
    final sorts = first.read(podcastEpisodeSortsProvider.notifier);
    sorts.setSort(_show, PodcastEpisodeSort.newest);
    expect(first.read(podcastEpisodeSortsProvider), isEmpty);
    sorts
      ..setSort(_show, PodcastEpisodeSort.oldest)
      ..setSort(_story, PodcastEpisodeSort.newest);
    await pumpEventQueue();

    final restarted = container()..read(podcastEpisodeSortsProvider);
    await pumpEventQueue();
    expect(restarted.read(podcastEpisodeSortsProvider), {
      _show.id: PodcastEpisodeSort.oldest,
      _story.id: PodcastEpisodeSort.newest,
    });
  });

  test('a backup adds its orders and skips damaged ones', () async {
    final sorts = container();
    final notifier = sorts.read(podcastEpisodeSortsProvider.notifier)
      ..setSort(_show, PodcastEpisodeSort.oldest);
    await notifier.restoreFromBackup('{"${_story.id}":"newest","other":"up"}');
    await notifier.restoreFromBackup('not json');
    expect(sorts.read(podcastEpisodeSortsProvider), {
      _show.id: PodcastEpisodeSort.oldest,
      _story.id: PodcastEpisodeSort.newest,
    });
  });
}
