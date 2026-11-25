import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// Whether [text] reads as a feed link rather than a search term.
bool looksLikeFeedLink(String text) {
  final value = text.trim().toLowerCase();
  if (value.contains(' ')) return false;
  return value.startsWith('http://') ||
      value.startsWith('https://') ||
      value.startsWith('feed:') ||
      value.startsWith('pcast:') ||
      value.startsWith('itpc:') ||
      value.startsWith('podcast:');
}

/// A length as "1 h 5 min" or "42 min".
String podcastLengthLabel(BuildContext context, Duration length) {
  final l10n = context.l10n;
  final minutes = (length.inSeconds / 60).ceil();
  if (minutes < 60) return l10n.podcastMinutes(minutes < 1 ? 1 : minutes);
  return l10n.podcastHoursMinutes(minutes ~/ 60, minutes % 60);
}

/// A publication date: day and month this year, with the year otherwise.
String podcastDateLabel(BuildContext context, DateTime date, {DateTime? now}) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final local = date.toLocal();
  final thisYear = (now ?? DateTime.now()).year == local.year;
  return (thisYear ? DateFormat.MMMd(locale) : DateFormat.yMMMd(locale)).format(
    local,
  );
}

/// Plain words for why a feed could not be read.
String podcastFeedErrorText(BuildContext context, Object? error) {
  final l10n = context.l10n;
  if (error is! PodcastFeedException) return l10n.podcastFeedErrorNetwork;
  return switch (error.kind) {
    PodcastFeedError.invalidUrl => l10n.podcastFeedErrorInvalidUrl,
    PodcastFeedError.network => l10n.podcastFeedErrorNetwork,
    PodcastFeedError.timeout => l10n.podcastFeedErrorTimeout,
    PodcastFeedError.httpStatus => l10n.podcastFeedErrorStatus(
      error.status ?? 0,
    ),
    PodcastFeedError.tooLarge => l10n.podcastFeedErrorTooLarge,
    PodcastFeedError.notAFeed => l10n.podcastFeedErrorNotAFeed,
    PodcastFeedError.noEpisodes => l10n.podcastFeedErrorNoEpisodes,
  };
}

/// Plain words for why a search or the chart failed.
String podcastDirectoryErrorText(BuildContext context, Object? error) {
  final l10n = context.l10n;
  if (error is! PodcastDirectoryException) {
    return l10n.podcastDirectoryErrorNetwork;
  }
  return switch (error.kind) {
    PodcastDirectoryError.network ||
    PodcastDirectoryError.timeout => l10n.podcastDirectoryErrorNetwork,
    PodcastDirectoryError.httpStatus => l10n.podcastDirectoryErrorStatus(
      error.status ?? 0,
    ),
    PodcastDirectoryError.badAnswer => l10n.podcastDirectoryErrorBadAnswer,
  };
}

/// Plain words for why a download failed.
String podcastDownloadErrorText(
  BuildContext context,
  PodcastDownloadFailure? failure,
) {
  final l10n = context.l10n;
  return switch (failure) {
    PodcastDownloadFailure.httpStatus => l10n.podcastDownloadErrorStatus,
    PodcastDownloadFailure.notAudio => l10n.podcastDownloadErrorNotAudio,
    PodcastDownloadFailure.storage => l10n.podcastDownloadErrorStorage,
    PodcastDownloadFailure.network || null => l10n.podcastDownloadErrorNetwork,
  };
}

/// Square show or episode artwork from the cover cache, decoded at its
/// drawn size, with a podcast glyph while it loads or when there is none.
class PodcastArtwork extends StatelessWidget {
  const PodcastArtwork({
    super.key,
    required this.url,
    this.size,
    this.borderRadius,
  });

  final String? url;

  /// Null fills the parent's square.
  final double? size;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? context.tokens.borderRadiusThumb;
    final colorScheme = Theme.of(context).colorScheme;
    Widget placeholder(BuildContext context) => LayoutBuilder(
      builder: (context, constraints) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: radius,
        ),
        alignment: Alignment.center,
        child: AppIcon.adaptive(
          Icons.podcasts,
          size: (size ?? constraints.biggest.shortestSide) * 0.4,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final link = url;
    if (link == null || !link.startsWith('http')) return placeholder(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = size ?? constraints.biggest.shortestSide;
        return CachedCoverImage(
          imageUrl: link,
          width: size,
          height: size,
          borderRadius: radius,
          memCacheWidth: side.isFinite ? (side * ratio).round() : null,
          placeholder: (context, _) => placeholder(context),
          errorWidget: (context, _, _) => placeholder(context),
        );
      },
    );
  }
}

/// A section title on the Podcasts page, optionally with a Show all link.
class PodcastSectionTitle extends StatelessWidget {
  const PodcastSectionTitle({
    super.key,
    required this.title,
    required this.inset,
    this.onShowAll,
  });

  final String title;
  final double inset;
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Text(
      title,
      style: theme.textTheme.titleMedium?.copyWith(
        color: theme.colorScheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
    );
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        inset,
        context.tokens.gapLg,
        inset,
        context.tokens.gapSm,
      ),
      child: Semantics(
        header: true,
        child: onShowAll == null
            ? heading
            : context.isMornye
            // Mornye makes the title the link, marked with a chevron.
            ? Align(
                alignment: AlignmentDirectional.centerStart,
                child: InkWell(
                  onTap: onShowAll,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: context.tokens.minTouchTarget,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: heading),
                        const SizedBox(width: 4),
                        AppIcon.adaptive(
                          Icons.chevron_right,
                          size: 15,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : Row(
                children: [
                  Expanded(child: heading),
                  TextButton(
                    onPressed: onShowAll,
                    child: Text(context.l10n.searchShowAll),
                  ),
                ],
              ),
      ),
    );
  }
}

/// The inset of the Podcasts page's titles and rows from the screen edge.
double podcastPageInset(BuildContext context) =>
    context.isMornye ? 20 : context.tokens.gapLg + 4;

/// Plays episodes from a list on screen, the visible list as the queue.
class PodcastEpisodePlayer {
  PodcastEpisodePlayer(this._ref);

  final Ref _ref;

  /// Plays [views] from [index]. A list of one show goes through the
  /// show's play action; a list across shows queues each with its own.
  Future<void> play(List<PodcastEpisodeView> views, int index) async {
    if (views.isEmpty) return;
    final start = views[index];
    final oneShow = views.every((view) => view.show.id == start.show.id);
    if (oneShow) {
      await _ref
          .read(podcastActionsProvider)
          .playEpisode(
            start.episode,
            start.show,
            queue: [for (final view in views) view.episode],
          );
      return;
    }
    await _ref.read(musicPlayerControllerProvider).playAll([
      for (final view in views)
        episodePlayable(
          view.episode,
          view.show,
          downloadedPath: view.downloadedPath,
        ),
    ], initialIndex: index);
    try {
      if (await _ref
          .read(podcastRepositoryProvider)
          .markEpisodeSeen(start.id)) {
        _ref.read(podcastStoreRevisionProvider.notifier).bump();
      }
    } on Object {
      // A seen mark is a nicety; playback has started.
    }
  }

  /// Plays [view] from [position], as a chapter row asks: a seek while it
  /// is the current item, else a start there.
  Future<void> playFrom(PodcastEpisodeView view, Duration position) async {
    final current = _ref.read(currentMediaItemProvider).value;
    final controller = _ref.read(musicPlayerControllerProvider);
    if (current?.id == view.id) {
      await controller.seek(position);
      return;
    }
    // The player resumes from the stored position, so store the chapter.
    await _ref
        .read(podcastProgressStoreProvider)
        .save(
          mediaId: view.id,
          kind: MediaKind.episode,
          collectionId: view.show.id,
          position: position,
          duration: view.episode.duration,
        );
    await play([view], 0);
  }
}

final podcastEpisodePlayerProvider = Provider<PodcastEpisodePlayer>(
  PodcastEpisodePlayer.new,
);

/// Shows a short message on the nearest messenger, if the page is still up.
void showPodcastMessage(BuildContext context, String message) {
  if (!context.mounted) return;
  showAppSnackBar(context, content: Text(message));
}

/// Runs [action] and words a feed error in a message.
Future<T?> runPodcastFeedAction<T>(
  BuildContext context,
  Future<T> Function() action,
) async {
  try {
    return await action();
  } on Object catch (error) {
    if (context.mounted) {
      showPodcastMessage(context, podcastFeedErrorText(context, error));
    }
    return null;
  }
}

/// Keeps [future] from surfacing as an unhandled error.
void ignorePodcastFuture(Future<void> future) =>
    unawaited(future.catchError((Object _) {}));
