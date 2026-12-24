import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/motion_artwork_store.dart';
import 'package:mornye/utils/logger.dart';

/// The moving cover the system may show for one item; [path] is null when
/// there is none.
typedef MovingCover = ({String id, String? artUri, String? path});

final _log = AppLogger('MovingCover');

/// What the player itself shows for this device's current item: a video that
/// is already here, while animated covers are on. Null while it is looked up.
final movingCoverProvider = Provider.autoDispose<MovingCover?>((ref) {
  final song = ref.watch(
    localMediaItemProvider.select((state) {
      final item = state.value;
      if (item == null) return null;
      return (
        id: item.id,
        artUri: item.artUri?.toString(),
        moves: mediaKindOf(item).isSong && item.extras?['trackArtwork'] != true,
        artwork: (
          album: item.album ?? '',
          artist: item.artist ?? '',
          source: item.extras?['source']?.toString() ?? '',
        ),
      );
    }),
  );
  if (song == null) return null;
  final found = song.moves
      ? ref.watch(songMotionArtworkProvider(song.artwork))
      : const AsyncData<MotionArtwork?>(null);
  if (found.isLoading && !found.hasValue) return null;
  final uri = Uri.tryParse(found.value?.source ?? '');
  return (
    id: song.id,
    artUri: song.artUri,
    path: uri?.scheme == 'file' ? uri!.toFilePath() : null,
  );
});

/// Offers each song's moving cover to the Lock Screen of iOS 26, for the
/// life of the app.
ProviderSubscription<MovingCover?> watchMovingCover(
  WidgetRef ref, {
  Future<void> Function(MovingCover cover) send = _send,
}) => ref.listenManual(movingCoverProvider, (_, cover) {
  if (cover != null) unawaited(send(cover));
}, fireImmediately: true);

Future<void> _send(MovingCover cover) async {
  try {
    await AudioService.setMovingCover(
      id: cover.id,
      artUri: cover.artUri,
      path: cover.path,
    );
  } on MissingPluginException {
    // No system player here.
  } on PlatformException catch (error) {
    _log.w('Could not offer the moving cover: ${error.code}');
  }
}
