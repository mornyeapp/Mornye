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

  String? pathFor(PlayableMedia media) =>
      _startedMedia?.id == media.id && _startedMedia?.source == media.source
      ? _startedPath
      : null;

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
    final resolved = pathFor(media);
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

/// On some Android outputs the audio clock can stop without a pause or an
/// error. The media session can still extrapolate from its last playing
/// state. Watch the deck's existing position samples, never the session clock.
class _AndroidBackgroundPlayback {
  _AndroidBackgroundPlayback(this.handler);

  final MusicPlayerHandler handler;

  // Null while the activity is in the background, otherwise a deadline on
  // the same monotonic clock as the player's position samples.
  Duration? _watchUntil = Duration.zero;
  Duration? _position;
  Duration _since = Duration.zero;
  int _generation = -1;
  bool _checking = false;
  Duration? _retriedAt;
  bool restarting = false;

  void lifecycle(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Opening a notification can take focus away for less than a tick.
      _watchUntil ??=
          handler._positionClock.elapsed + const Duration(seconds: 5);
    } else if (state == AppLifecycleState.detached) {
      _watchUntil = Duration.zero;
      reset();
    } else {
      _watchUntil = null;
    }
  }

  void reset() {
    _position = null;
    _retriedAt = null;
  }

  void observe(Duration position) {
    if (restarting) return;
    final now = handler._positionClock.elapsed;
    final until = _watchUntil;
    if (_retriedAt == null && until != null && now >= until) {
      _position = null;
      return;
    }
    final generation = handler._playRequestGeneration;
    if (_generation != generation || position != _position) {
      // Pausing can drain a few samples. Only real progress rearms a retry.
      final retry = _retriedAt;
      if (_generation != generation ||
          (retry != null &&
              position - retry >= const Duration(milliseconds: 500))) {
        _retriedAt = null;
      }
      _generation = generation;
      _position = position;
      _since = now;
      return;
    }
    if (_checking || now - _since < const Duration(seconds: 2)) return;
    _since = now;
    final media = handler._current;
    final duration = handler.mediaItem.value?.duration ?? media?.duration;
    // A remote source may be buffering. Direct output owns route recovery,
    // and a deck near the end may already be handing off to the next one.
    if (media == null ||
        media.kind.isLive ||
        handler._failures.pathFor(media)?.startsWith('/') != true ||
        (duration != null &&
            duration > Duration.zero &&
            duration - position < const Duration(seconds: 1)) ||
        !_canRestart) {
      return;
    }
    _checking = true;
    unawaited(_recover(handler._player, media, generation, position));
  }

  bool get _canRestart =>
      !handler._disposed &&
      handler._sourceReady &&
      !handler._shouldIgnoreComplete &&
      !handler._androidFocusSuspended &&
      !handler._playbackAutomation.blocksPlayback &&
      !handler._autoMix.crossfading &&
      !handler._cast.active &&
      !handler._player.isDirect &&
      !handler._player.needsSourceReload &&
      handler._player.state == PlaybackDeckState.playing &&
      handler.playbackState.value.playing &&
      handler.playbackState.value.processingState == AudioProcessingState.ready;

  Future<void> _recover(
    PlaybackDeck player,
    PlayableMedia media,
    int generation,
    Duration position,
  ) async {
    final engine = handler._activeDeck;
    bool current() =>
        identical(player, handler._player) &&
        identical(engine, handler._activeDeck) &&
        handler._isCurrentPlayRequest(generation, media);
    bool frozen() => current() && _canRestart && _position == position;
    try {
      // Confirm the last sample before touching the output. A pause, skip,
      // seek or a real loss of focus may have arrived in the meantime.
      if (engine is Media3PlaybackDeck && !await engine.isOutputPlaying()) {
        return;
      }
      final inCall = await handler._dependencies.callActive();
      if (!frozen()) return;
      final actual = await player.getCurrentPosition();
      if (!frozen() || actual != position) return;
      if (inCall || _retriedAt != null) {
        // Never spin on a broken output or leave its notification running.
        _log.w('Background playback still stalled, pausing');
        handler._broadcastPosition(position, force: true);
        await handler.pause();
        return;
      }
      await handler._serializeSourceChange(() async {
        if (!frozen()) return;
        _log.w('Android background playback stalled, resuming in place');
        restarting = true;
        _retriedAt = position;
        await player.pause();
        if (!current() ||
            handler._shouldIgnoreComplete ||
            player.needsSourceReload ||
            player.state != PlaybackDeckState.paused) {
          return;
        }
        await player.resume();
        if (current()) handler._broadcastPosition(position, force: true);
      });
    } catch (error, stack) {
      if (current() && restarting) {
        handler._reportPlaybackError(player, error, stack);
      } else if (current()) {
        _log.w(
          'Could not confirm background playback progress: ${error.runtimeType}',
        );
      }
    } finally {
      restarting = false;
      _checking = false;
      _since = handler._positionClock.elapsed;
    }
  }
}
