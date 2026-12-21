import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';

/// The id of the user playlist this device plays from, or null once another
/// queue took its place or another device plays.
final playingPlaylistProvider = NotifierProvider<PlayingPlaylist, String?>(
  PlayingPlaylist.new,
);

class PlayingPlaylist extends Notifier<String?> {
  String? _starting;
  int? _queue;

  int? get _currentQueue =>
      ref.read(musicPlayerRuntimeProvider).handler?.queueGeneration;

  @override
  String? build() {
    _queue = _currentQueue;
    if (ref.watch(activeRemotePlaybackProvider) == null) {
      ref.listen(playQueueProvider, (_, _) => _onQueue());
    }
    return null;
  }

  void _onQueue() {
    final queue = _currentQueue;
    if (queue == _queue) return;
    _queue = queue;
    state = _starting;
  }

  /// Runs [play], which starts the songs of playlist [id]; null stands for
  /// a list that is no playlist.
  Future<void> follow(String? id, Future<void> Function() play) async {
    _starting = id;
    try {
      await play();
    } finally {
      if (ref.mounted) _onQueue();
      if (_starting == id) _starting = null;
    }
  }
}
