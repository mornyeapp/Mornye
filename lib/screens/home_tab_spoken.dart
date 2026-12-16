part of 'home_tab.dart';

/// Covers a spoken or station shelf shows at most.
const _homeSpokenShelfLimit = 20;

/// An episode or a book that was started and not finished.
@immutable
class _HomeSpokenItem {
  const _HomeSpokenItem.episode(PodcastEpisodeView this.episode) : book = null;

  const _HomeSpokenItem.book(
    ({Audiobook book, AudiobookProgress progress}) this.book,
  ) : episode = null;

  final PodcastEpisodeView? episode;
  final ({Audiobook book, AudiobookProgress progress})? book;

  DateTime get updatedAt =>
      episode?.progress?.updatedAt ?? book?.progress.updatedAt ?? DateTime(0);

  double get fraction =>
      episode?.progress?.fraction ?? book?.progress.fraction ?? 0;

  Duration get remaining =>
      episode?.progress?.remaining ?? book?.progress.remaining ?? Duration.zero;
}

/// Episodes and books started and not finished, the one heard last first.
final _homeSpokenContinueProvider =
    FutureProvider.autoDispose<List<_HomeSpokenItem>>((ref) async {
      final episodes = await ref.watch(podcastInProgressProvider.future);
      final books = await ref.watch(audiobooksInProgressProvider.future);
      final items = [
        for (final episode in episodes) _HomeSpokenItem.episode(episode),
        for (final book in books) _HomeSpokenItem.book(book),
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return items.take(_homeSpokenShelfLimit).toList();
    });

/// "12 min left" and the like, for [remaining] of a spoken item.
String _homeTimeLeft(AppLocalizations l10n, Duration remaining) {
  final minutes = remaining.inMinutes;
  final String time;
  if (minutes < 1) {
    time = l10n.spokenSeconds(remaining.inSeconds);
  } else if (minutes < 60) {
    time = l10n.listeningStatsMinutes(minutes);
  } else {
    final hours = l10n.profileHours('${remaining.inHours}');
    final rest = minutes % 60;
    time = rest == 0 ? hours : '$hours ${l10n.listeningStatsMinutes(rest)}';
  }
  return l10n.spokenTimeLeft(time);
}

/// The cover of a spoken item or station: [art] when it loads, else
/// [icon] on the placeholder fill.
class _HomeSpokenCover extends StatelessWidget {
  const _HomeSpokenCover({
    required this.art,
    required this.icon,
    required this.size,
  });

  final String? art;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final art = this.art;
    if (art == null || art.isEmpty) {
      return ColoredBox(
        color: colorScheme.surfaceContainerHighest,
        child: Center(
          child: AppIcon(icon, size: 32, color: colorScheme.onSurfaceVariant),
        ),
      );
    }
    return PlayerArtwork(
      artUri: art,
      colorScheme: colorScheme,
      cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
      iconSize: 32,
    );
  }
}

/// Pick up where you left off: a cover per item with how far it got, and
/// the time left under the title. A tap resumes it.
class _HomeSpokenContinueShelf extends ConsumerWidget {
  const _HomeSpokenContinueShelf({required this.items, required this.inset});

  final List<_HomeSpokenItem> items;
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final mornye = context.isMornye;
    return _HomeShelfSize(
      inset: inset,
      builder: (context, coverSize) => _HomeShelf(
        inset: inset,
        coverSize: coverSize,
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          final episode = item.episode;
          final book = item.book?.book;
          final title = episode?.episode.title ?? book!.title;
          final timeLeft = _homeTimeLeft(l10n, item.remaining);
          final cover = Stack(
            fit: StackFit.expand,
            children: [
              _HomeSpokenCover(
                art: episode != null
                    ? episode.episode.imageUrl ?? episode.show.imageUrl
                    : book!.coverPath,
                icon: radioTabPageIcon(
                  episode != null
                      ? RadioTabPage.podcasts
                      : RadioTabPage.audiobooks,
                  mornye: mornye,
                ),
                size: coverSize,
              ),
              PositionedDirectional(
                start: 8,
                end: 8,
                bottom: 8,
                // On a computer a thin white track, as artwork overlays are.
                child: _homeMornyeDesktop(context)
                    ? AppProgressIndicator.linear(
                        value: item.fraction,
                        minHeight: 3,
                        borderRadius: BorderRadius.circular(1.5),
                        wavy: false,
                        color: Colors.white,
                        trackColor: Colors.black.withValues(alpha: 0.35),
                      )
                    : AppProgressIndicator.linear(
                        value: item.fraction,
                        minHeight: 4,
                        borderRadius: BorderRadius.circular(2),
                        wavy: false,
                      ),
              ),
            ],
          );
          return _HomeShelfTile(
            size: coverSize,
            title: title,
            subtitle: timeLeft,
            semanticLabel: '$title, $timeLeft',
            cover: cover,
            onTap: () {
              if (episode != null) {
                playEpisode(ref, episode.episode, episode.show);
              } else {
                playBook(ref, book!);
              }
            },
          );
        },
      ),
    );
  }
}

/// The newest episodes of the followed shows. A tap plays one.
class _HomeNewEpisodesShelf extends ConsumerWidget {
  const _HomeNewEpisodesShelf({required this.episodes, required this.inset});

  final List<PodcastEpisodeView> episodes;
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mornye = context.isMornye;
    return _HomeShelfSize(
      inset: inset,
      builder: (context, coverSize) => _HomeShelf(
        inset: inset,
        coverSize: coverSize,
        itemCount: episodes.length,
        itemBuilder: (context, index) {
          final view = episodes[index];
          return _HomeShelfTile(
            size: coverSize,
            title: view.episode.title,
            subtitle: view.show.title,
            semanticLabel: '${view.episode.title}, ${view.show.title}',
            cover: _HomeSpokenCover(
              art: view.episode.imageUrl ?? view.show.imageUrl,
              icon: radioTabPageIcon(RadioTabPage.podcasts, mornye: mornye),
              size: coverSize,
            ),
            onTap: () => playEpisode(ref, view.episode, view.show),
          );
        },
      ),
    );
  }
}

/// The favorite stations. A tap plays one, with the favorites as the queue
/// so Next and Previous change station.
class _HomeStationsShelf extends ConsumerWidget {
  const _HomeStationsShelf({required this.stations, required this.inset});

  final List<RadioStation> stations;
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mornye = context.isMornye;
    final label = context.l10n.libraryLiveRadio;
    return _HomeShelfSize(
      inset: inset,
      builder: (context, coverSize) => _HomeShelf(
        inset: inset,
        coverSize: coverSize,
        itemCount: stations.length,
        itemBuilder: (context, index) {
          final station = stations[index];
          // Where it broadcasts from, else what it plays.
          final about = station.country.isNotEmpty
              ? station.country
              : station.tags.firstOrNull ?? '';
          final subtitle = about.isEmpty ? label : about;
          return _HomeShelfTile(
            size: coverSize,
            title: station.name,
            subtitle: subtitle,
            semanticLabel: '${station.name}, $label',
            cover: _HomeSpokenCover(
              art: station.artUrl,
              icon: radioTabPageIcon(RadioTabPage.stations, mornye: mornye),
              size: coverSize,
            ),
            onTap: () =>
                ref.read(radioProvider.notifier).play(station, among: stations),
          );
        },
      ),
    );
  }
}
