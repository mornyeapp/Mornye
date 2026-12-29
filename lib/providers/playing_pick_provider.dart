import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';

/// Which of Home's Top Picks this device plays from, or null once another
/// queue took its place or another device plays.
final playingPickProvider = NotifierProvider<PlayingPick, String?>(
  PlayingPick.new,
);

class PlayingPick extends Notifier<String?> {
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

  /// Runs [play], which starts pick [id]. The pick counts as playing from the
  /// press on, so it does not leave Home while its songs load, and gives its
  /// place back when nothing started.
  ///
  /// Answers whether it started: as [play] says, or by the new queue.
  Future<bool> follow(String id, Future<Object?> Function() play) async {
    final before = state;
    final queue = _currentQueue;
    _starting = id;
    state = id;
    try {
      final started = await play() == true;
      return started || (ref.mounted && _currentQueue != queue);
    } finally {
      if (ref.mounted && _starting == id) {
        if (_currentQueue == queue) {
          state = before;
        } else {
          _onQueue();
        }
        _starting = null;
      }
    }
  }
}
