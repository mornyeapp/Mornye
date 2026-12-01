import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';

/// [episode] of [show] as a queue item: its downloaded file when there is
/// one, else its audio link.
PlayableMedia episodePlayable(
  PodcastEpisode episode,
  PodcastShow show, {
  String? downloadedPath,
}) => PlayableMedia(
  id: episode.id,
  kind: MediaKind.episode,
  collectionId: show.id,
  source: downloadedPath ?? episode.audioUrl,
  title: episode.title,
  artist: show.title,
  album: show.title,
  artUri: episode.imageUrl ?? show.imageUrl,
  duration: episode.duration,
  explicit: episode.explicit,
  genre: show.categories.isEmpty ? null : show.categories.first,
);

/// The queue items of [book]: every part, in order.
List<PlayableMedia> bookPlayables(Audiobook book) {
  final art = book.coverPath == null ? null : Uri.file(book.coverPath!);
  return [
    for (final part in book.parts)
      PlayableMedia(
        id: book.partMediaId(part.index),
        source: part.source,
        title: part.title.isNotEmpty ? part.title : book.title,
        artist: book.author,
        album: book.title,
        artUri: art?.toString(),
        duration: part.duration,
        kind: MediaKind.book,
        collectionId: book.id,
      ),
  ];
}
