import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/music_player_provider.dart';

/// Where the current song stands in a page's own track list, or -1. It keeps
/// the previous song while the next one is looked up, so what follows it
/// does not blink between two songs. The list is the page's own instance.
final currentTrackIndexProvider = Provider.autoDispose.family<int, List<Track>>(
  (ref, tracks) {
    final identity = ref.watch(
      currentTrackIdentityProvider.select((state) => state.value),
    );
    if (identity == null) return -1;
    return tracks.indexWhere(
      (track) => identity.matches(catalogTrackKey(track)),
    );
  },
);
