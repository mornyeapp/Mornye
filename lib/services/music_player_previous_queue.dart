part of 'music_player_service.dart';

/// Keeps the queue that something else played over, one at a time, so the
/// listener can go back to it, also after a restart.
class _PreviousQueue {
  _PreviousQueue(this.handler);

  final MusicPlayerHandler handler;

  /// Whether there is a queue to go back to; null until storage was asked.
  final available = ValueNotifier<bool?>(null);

  /// The replaced queue while it is not known yet what replaces it.
  KeptPlaybackQueue? _leaving;

  /// The queue playing now was put here by a linked device.
  bool _linked = false;

  /// Asks the storage once whether an earlier run kept a queue.
  Future<void> look() async {
    if (available.value != null) return;
    try {
      final kept = await handler._dependencies.sessionDatabase
          .hasPreviousQueue();
      available.value ??= kept;
    } catch (error) {
      _log.w('Could not look for the previous queue: $error');
    }
  }

  /// Notes the queue about to be replaced. While the rest of a list still
  /// loads, the queue holds only the song picked from it, so the one noted
  /// before that pick stays.
  void leave({required bool linked}) {
    if (handler._pendingQueue == null) _leaving = snapshot();
    _linked = linked;
  }

  /// Keeps the noted queue once the new one is complete, unless it is the
  /// same list started again.
  void settle() {
    final leaving = _leaving;
    _leaving = null;
    if (leaving == null) return;
    if (_sameSongs(leaving.queue.media, handler._media)) {
      // This device's own queue coming back from another one stays its own.
      _linked = false;
      return;
    }
    store(leaving);
  }

  /// Puts [current] in the place of the queue that now plays again; null
  /// empties it.
  void swap(KeptPlaybackQueue? current) {
    _leaving = null;
    if (current != null) return store(current);
    available.value = false;
    unawaited(handler._sessionWriter.clearPrevious());
  }

  void store(KeptPlaybackQueue queue) {
    available.value = true;
    unawaited(handler._sessionWriter.keepPrevious(queue));
  }

  /// The queue playing now, or null when it is not one to keep: a station, a
  /// linked device's, or, without [single], one chosen song with whatever
  /// Autoplay added to it.
  KeptPlaybackQueue? snapshot({bool single = false}) {
    final media = handler._media;
    final index = handler._index;
    if (_linked || index < 0 || index >= media.length) return null;
    if (media.any((item) => item.kind.isLive)) return null;
    if (!single && media.where((item) => !item.autoplay).length < 2) {
      return null;
    }
    return (
      queue: handler._sessionQueue(),
      index: index,
      position: handler.playbackState.value.position,
      shuffle: handler._shuffle,
      repeatMode: handler._repeatMode.name,
    );
  }

  /// Whether both hold the same chosen songs, in any order.
  static bool _sameSongs(List<PlayableMedia> a, List<PlayableMedia> b) {
    Set<String> chosen(List<PlayableMedia> media) => {
      for (final item in media)
        if (!item.autoplay) item.source,
    };
    return setEquals(chosen(a), chosen(b));
  }
}
