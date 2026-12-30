import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('PlayerTrackNavigation');

Future<void> openPlayingArtist(
  BuildContext context,
  WidgetRef ref,
  MediaItem mediaItem,
) async {
  final track = ref.read(playerCollectionTrackProvider(mediaItem)).value;
  // A downloaded track's source is the service its audio came from, not a
  // metadata catalog; the lookup follows the Metadata Priority list instead.
  await navigateToArtistCredits(
    context,
    artistNames: mediaItem.artist ?? '',
    artistIds: track?.artistId,
  );
}

Future<void> openPlayingAlbum(
  BuildContext context,
  WidgetRef ref, {
  required MediaItem mediaItem,
  required String source,
}) => MetadataNavigation.run(context, (tap) async {
  var albumName = (mediaItem.album ?? '').trim();
  var artist = mediaItem.artist;
  // A guest credit on the player may differ from the album artist. Resolve
  // the saved song first, even for a queue restored from a file path.
  final item = source.isEmpty || source == mediaItem.extras?['source']
      ? mediaItem
      : mediaItem.copyWith(extras: {...?mediaItem.extras, 'source': source});
  final song = ref.listenManual(
    playerCollectionTrackProvider(item).future,
    (_, _) {},
  );
  try {
    final track = await tap
        .waitFor(song.read())
        .timeout(const Duration(seconds: 1));
    if (track == null) return;
    if (track.albumName.trim().isNotEmpty) albumName = track.albumName.trim();
    final owner = track.albumArtist?.trim() ?? '';
    artist = owner.isNotEmpty ? owner : track.artistName;
  } on Object catch (error) {
    _log.w('Could not resolve the playing song: ${error.runtimeType}');
  } finally {
    song.close();
  }

  if (!context.mounted || !tap.active || albumName.isEmpty) return;
  await navigateToAlbum(
    context,
    askFirst: true,
    albumName: albumName,
    artistName: artist,
    coverUrl: mediaItem.artUri?.toString(),
  );
}, target: (mediaItem.id, source));
