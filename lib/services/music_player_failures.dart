part of 'music_player_service.dart';

/// Bounds automatic skips across missing files and unsupported formats.
/// A successful start or a new transport request begins a new attempt.
class _MusicFailures {
  _MusicFailures(this.handler);

  final MusicPlayerHandler handler;
  int _failures = 0;
  int _skipGeneration = -1;
  int _queueLimit = 0;
  int? _checkingGeneration;
  PlayableMedia? _startedMedia;
  String? _startedPath;

  bool get checking => _checkingGeneration == handler._playRequestGeneration;

  void started(PlayableMedia media, String? path) {
    // A receiver can take a song and fail it at play: a run of such skips
    // goes on counting.
    if (!handler._cast.active && !_networkLibrarySource(media)) _failures = 0;
    _startedMedia = media;
    _startedPath = path;
  }

  AndroidMixer? androidFallback(
    PlayableMedia media,
    String? path,
    Object error,
  ) {
    if (!handler._dependencies.isAndroid ||
        handler._cast.active ||
        !media.kind.isSong ||
        path == null ||
        !path.startsWith('/') ||
        MusicPlayerHandler._requiresDsd(media)) {
      return null;
    }
    final player = handler._player;
    if (player is! ClipPlaybackDeck) return null;
    final engine = player.inner;
    return engine is Media3EngineDeck ? engine.fallbackFor(error) : null;
  }

  Future<void> onRuntimeError(
    PlaybackDeck player,
    Object error,
    StackTrace stack,
  ) async {
    if (handler._disposed ||
        !identical(player, handler._player) ||
        handler._playbackError != null ||
        checking) {
      return;
    }
    final index = handler._index;
    if (index < 0 ||
        index >= handler._media.length ||
        '$error'.contains('MEDIA_ERROR_SERVER_DIED')) {
      handler._reportPlaybackError(player, error, stack);
      return;
    }
    final generation = handler._playRequestGeneration;
    final media = handler._media[index];
    final resolved =
        _startedMedia?.id == media.id && _startedMedia?.source == media.source
        ? _startedPath
        : null;
    final mixer = androidFallback(media, resolved, error);
    final position = handler.playbackState.value.position;
    // Pause can cancel recovery before the new decoder has a playhead.
    // The next Play must still resume the same song at this position.
    if (mixer != null) handler._pendingRestorePosition = position;
    handler._sourceReady = false;
    _checkingGeneration = generation;
    try {
      final startPaused = handler._userPaused || handler._interruptionActive;
      if (await skipMissing(
        media,
        resolved,
        generation,
        startPaused: startPaused,
        sourceFailed: mixer == null && error is! UsbOutputUnavailable,
      )) {
        return;
      }
      if (!handler._isCurrentPlayRequest(generation, media) ||
          handler._cast.skipRefused(
            media,
            error,
            generation,
            startPaused: startPaused,
          )) {
        return;
      }
      if (mixer != null) {
        // A SAF descriptor was released after preparation. Resolve the
        // song again, including a fresh lease, before changing engines.
        await handler._playIndex(
          handler._index,
          recordHistory: false,
          startPaused:
              startPaused || handler._userPaused || handler._interruptionActive,
          startPosition: position,
          androidMixer: mixer,
        );
        return;
      }
      // The native gapless queue can reject a file after its start hook.
      // Reopen it through normal preparation, where recovery is bounded.
      if (error is MediaKitFileException &&
          handler._formats.canRecoverFile(media, resolved)) {
        await handler._playIndex(
          index,
          recordHistory: false,
          startPaused: startPaused,
        );
        return;
      }
      handler._reportPlaybackError(player, error, stack);
    } finally {
      if (_checkingGeneration == generation) _checkingGeneration = null;
    }
  }

  static bool _networkLibrarySource(PlayableMedia media) =>
      media.source.startsWith('network://') ||
      media.originSource?.startsWith('network://') == true ||
      (Platform.isWindows &&
          windowsPathIdentity(media.source)?.startsWith('//') == true);

  /// Skip an unavailable network song in place. Only confirmed absence of a
  /// local file permits removing its queue entries.
  Future<bool> skipMissing(
    PlayableMedia media,
    String? resolved,
    int generation, {
    required bool startPaused,
    bool sourceFailed = true,
  }) async {
    if (handler._pendingQueue != null && !await handler._ensureQueue()) {
      return true;
    }
    if (!handler._isCurrentPlayRequest(generation, media)) return true;
    if (_networkLibrarySource(media)) {
      if (handler._cast.active ||
          !sourceFailed ||
          !canSkip(generation, startPaused: startPaused)) {
        return false;
      }
      _log.w('Skipping unavailable network audio: ${media.title}');
      playNext();
      return true;
    }
    // A null local resolution can mean recovery from a paired device failed.
    // It is not evidence that the remotely recoverable song should be removed.
    if (media.isNetwork ||
        media.originSource != null ||
        (resolved == null && !media.isContentUri) ||
        _MusicFormats._isUrl(resolved ?? '')) {
      return false;
    }
    final path = media.isContentUri || handler._formats.owns(resolved)
        ? media.source
        : resolved ?? media.source;
    if (path.isEmpty) return false;
    final access = await handler._dependencies.fileAccess(path);
    if (!handler._isCurrentPlayRequest(generation, media)) return true;
    if (access is! FileAccessMissing) return false;
    _recordFailure(generation);
    final removed = handler._pruneQueuedSource(media.source);
    if (removed == null) return false;
    handler._autoplay.dismiss(media);
    _log.w('Removing missing local audio from the queue: ${media.title}');
    handler._runtime.notifyMissingSong(media.title);
    final count = handler._media.length;
    final next = removed.nextIndex;
    // Source changes are serialized. Do not await a new one from _loadIndex.
    final Future<void> reaction;
    if (count == 0 ||
        (next >= count && handler._repeatMode != AudioServiceRepeatMode.all)) {
      reaction = handler.stop(keepResume: false);
    } else {
      reaction = handler._playIndex(
        next < count
            ? next
            : handler._beginRepeatPass(handler._repeatPassStart()),
        startPaused: startPaused,
      );
    }
    _skipGeneration = handler._playRequestGeneration;
    unawaited(
      reaction.catchError((Object error) {
        _log.w('Could not update playback after a missing file: $error');
      }),
    );
    return true;
  }

  void _recordFailure(int generation) {
    if (_failures == 0 || generation != _skipGeneration) {
      _failures = 0;
      // Autoplay additions cannot keep a failing pass running forever.
      _queueLimit = handler._media.length;
    }
    _failures++;
  }

  bool canSkip(int generation, {required bool startPaused, int? limit}) {
    _recordFailure(generation);
    final count = handler._media.length;
    final repeatAll = handler._repeatMode == AudioServiceRepeatMode.all;
    return !startPaused &&
        !handler._userPaused &&
        handler._repeatMode != AudioServiceRepeatMode.one &&
        (handler._index + 1 < count || (repeatAll && count > 1)) &&
        _failures < min(_queueLimit, limit ?? _queueLimit);
  }

  void playNext() {
    final next = handler._index + 1 < handler._media.length
        ? handler._index + 1
        : handler._beginRepeatPass(handler._repeatPassStart());
    // Finish the failed source change before opening the next song.
    final playing = handler._playIndex(next);
    _skipGeneration = handler._playRequestGeneration;
    unawaited(
      playing.catchError((Object error) {
        _log.w('Could not play the next song: $error');
      }),
    );
  }
}
