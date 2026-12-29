import 'package:flutter/foundation.dart';
import 'package:mornye/providers/library_collections_provider.dart';

/// Puts the songs a finger carries into a playlist and returns what is left
/// to say, or null where the pocket shows it.
typedef SongsDrop =
    Future<String?> Function(Object songs, UserPlaylistCollection playlist);

/// What a finger carries through the Library, for the playlists that wait
/// outside its page.
abstract final class SongsInHand {
  /// Null while no finger carries songs away.
  static final ValueNotifier<SongsDrop?> drop = ValueNotifier(null);

  /// Whether they are over a place that says itself what it would do, which
  /// leaves their chip the cover alone.
  static final ValueNotifier<bool> named = ValueNotifier(false);
}
