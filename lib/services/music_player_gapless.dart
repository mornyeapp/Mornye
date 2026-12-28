part of 'music_player_service.dart';

/// Gapless playback: queues the next song on a continuous output, or loads it
/// on a second deck shortly before the current one ends and starts it the
/// moment the current one completes,
/// chained natively where the engine can (see [PlaybackDeck.setNextDeck]).
/// AutoMix replaces it while on, except before the next track of the same
/// album ([_MusicAutoMix.playsAlbumStraight]). Repeat one and USB output
/// keep the ordinary transition, which loads the next song after the end.
class _MusicGapless {
  _MusicGapless(this.handler);

  /// How long before the end the next song loads, in song time at normal
  /// speed; it grows with a faster speed (`_songLead`).
  static const lead = Duration(seconds: 30);

  final MusicPlayerHandler handler;
  final _pins = <String>{};
  PlaybackDeck? _prepared;
  PlaybackDeck? _queuedDeck;
  Object? _queuedRead;
  PlayableMedia? _next;
  String? _nextPath;
  Duration? _nextDuration;
  double _nextVolume = 1;
  bool _nextIsCopy = false;
  int _nextIndex = -1;
  int _queueRevision = -1;
  int _playGeneration = -1;
  int _generation = 0;
  String? _attempt;
  bool _preparing = false;

  Set<String> get pinnedPaths => _pins;

  bool get _enabled {
    final settings = handler._settings;
    // AutoMix leaves CUE tracks alone; the next one of the file plays on.
    final cue = handler._playsCueTrack;
    return settings.gaplessPlayback &&
        !handler._cast.active &&
        (!settings.autoMix ||
            playbackExclusiveOutput.value ||
            cue ||
            _albumStraight) &&
        !handler._songsUnchanged &&
        // Exclusive devices must be fed by their existing output instance.
        (!playbackExclusiveOutput.value || _queueOutput != null || cue) &&
        !handler._player.isDirect &&
        !handler._disposed &&
        handler._sourceReady &&
        // The next song must stay silent until Play.
        !handler._sleepAtEndOfSong &&
        handler._repeatMode != AudioServiceRepeatMode.one;
  }

  /// AutoMix skips the next track of the same album; it joins here once a
  /// mix under way has finished.
  bool get _albumStraight =>
      !handler._autoMix.crossfading && handler._autoMix.playsAlbumStraight;

  ClipPlaybackDeck? get _queueOutput {
    final output = handler._player;
    return output is ClipPlaybackDeck && output.canQueueNextSource
        ? output
        : null;
  }

  bool _current(int generation) =>
      generation == _generation &&
      _enabled &&
      _playGeneration == handler._playRequestGeneration &&
      _queueRevision == handler._sessionQueueRevision;

  /// Whether [onPosition] may act on a position near [estimate]: it drops a
  /// prepared song no longer next, and prepares the next one once [lead]
  /// remains. A second of slack keeps the tick that crosses [lead] read.
  /// Keep in step with the early returns of [onPosition].
  bool wantsPosition(Duration estimate) {
    if (_preparing) return false;
    if (_prepared != null || _queuedDeck != null) return !_current(_generation);
    if (!_enabled) return false;
    final duration = handler.mediaItem.value?.duration;
    return duration != null &&
        duration > Duration.zero &&
        duration - estimate <=
            _songLead(lead) + _songTime(const Duration(seconds: 1)) &&
        _attempt !=
            '${handler._playRequestGeneration}:${handler._sessionQueueRevision}';
  }

  void onPosition(Duration position) {
    if (_preparing) return;
    if (_prepared != null || _queuedDeck != null) {
      if (!_current(_generation)) unawaited(cancel());
      return;
    }
    if (!_enabled) return;
    final duration = handler.mediaItem.value?.duration;
    if (duration == null ||
        duration <= Duration.zero ||
        duration - position > _songLead(lead)) {
      return;
    }
    final key =
        '${handler._playRequestGeneration}:${handler._sessionQueueRevision}';
    if (_attempt == key) return;
    _attempt = key;
    unawaited(_prepare(duration - position));
  }

  /// How long before the end, in clock time, a network song stops waiting
  /// for its local copy and loads from the server instead.
  static const _serverLead = Duration(seconds: 10);

  /// Prepares the next song while [remaining] of the current one plays.
  Future<void> _prepare(Duration remaining) async {
    _preparing = true;
    final generation = ++_generation;
    _playGeneration = handler._playRequestGeneration;
    _queueRevision = handler._sessionQueueRevision;
    final index = handler._index;
    final nextIndex = index + 1 < handler._media.length
        ? index + 1
        : handler._repeatMode == AudioServiceRepeatMode.all
        ? handler._repeatPassStart()
        : -1;
    PlaybackDeck? deck;
    ContentUriPlaybackLease? lease;
    final read = Object();
    try {
      if (index < 0 || nextIndex < 0 || nextIndex == index) return;
      final next = handler._media[nextIndex];
      // A prepared song plays at the current one's speed and pitch; one
      // keeping others loads after the ordinary transition, at its own.
      if (!handler._sameTempo(handler._media[index], next)) return;
      final nextCue = await handler._cue.resolve(next.source);
      if (!_current(generation)) return;
      // A sheet that cannot be read is reported by the ordinary transition.
      if (isCueVirtualPath(next.source) && nextCue == null) return;
      if (nextCue != null &&
          await _continueCueTrack(generation, index, nextIndex, nextCue)) {
        return;
      }
      final audio = nextCue == null
          ? next
          : MusicPlayerHandler._cueAudio(next, nextCue);
      // DSD needs the USB output, which the ordinary transition opens.
      if (MusicPlayerHandler._requiresDsd(audio)) return;
      // A station or streamed episode opens through the stream gateway, and
      // an episode or audiobook file begun before resumes where it stopped:
      // both need the ordinary transition.
      if (_opensThroughGateway(next)) return;
      if (next.kind.isSpoken &&
          await handler._storedResume(next) > Duration.zero) {
        return;
      }
      if (!_current(generation)) return;
      // A network song still downloading may finish in time to open from
      // disk, which a native queue needs to start it without a gap.
      if (next.source.startsWith('network://')) {
        await handler._prefetch.ready(
          next,
          _clockTime(remaining) - _serverLead,
        );
        if (!_current(generation)) return;
      }
      if (handler._dependencies.isAndroid && audio.isContentUri) {
        lease = await handler._openPlaybackLease(audio, read);
        if (!_current(generation)) return;
      }
      final path = lease?.path ?? await handler._formats.resolve(audio);
      if (path == null || !_current(generation)) return;
      final isCopy =
          (audio.isContentUri && lease == null) ||
          handler._sourceCache.ownsPath(path) ||
          handler._formats.owns(path);
      if (isCopy) _pins.add(path);
      // Tag edits must also invalidate a gain read still in flight.
      _next = next;
      final volume = await handler._volumeFor(
        next,
        path,
        cacheKey: audio.isContentUri ? audio.source : null,
        displayName: lease?.displayName,
      );
      if (!_current(generation)) return;
      // A native queue starts the next file at its beginning.
      final output = _queueOutput;
      if (output != null && nextCue == null) {
        _rememberSourceFormat(output, path, audio);
        _queuedDeck = output;
        final queuedRead = Object();
        safPlayerLyrics.retain(read, queuedRead);
        _queuedRead = queuedRead;
        _nextIndex = nextIndex;
        _nextPath = path;
        _nextDuration = next.duration;
        _nextVolume = volume;
        _nextIsCopy = isCopy;
        var accepted = false;
        try {
          final queued = await output.queueNextSource(
            path,
            volume: volume,
            arriving: handler._runtime.arrivingStream(path) != null,
            onStarted: () {
              if (generation == _generation && identical(_queuedDeck, output)) {
                unawaited(
                  handoff(sourceStarted: true).catchError((Object error) {
                    _log.w('Gapless source handoff failed: $error');
                    return false;
                  }),
                );
              }
            },
          );
          if (queued && _current(generation)) {
            accepted = true;
            _log.d('Gapless queued on the current output');
            return;
          }
        } finally {
          if (!accepted && identical(_queuedRead, queuedRead)) {
            _queuedDeck = null;
            _queuedRead = null;
            try {
              await (output as QueuedPlaybackDeck).clearNextSource();
            } finally {
              safPlayerLyrics.release(queuedRead);
            }
          }
        }
        // The native queue declined. Ordinary completion loads the next song.
        return;
      }
      // Exclusive devices must be fed by their existing output instance.
      if (playbackExclusiveOutput.value) return;
      deck = handler._createDeck(
        'music-gapless-$generation-${DateTime.now().microsecondsSinceEpoch}',
      );
      if (deck case final ClipPlaybackDeck clipped) {
        clipped.clip = nextCue?.clip;
      }
      handler._listenToPlayer(deck);
      _rememberSourceFormat(deck, path, audio);
      await deck.configureOutput();
      await deck.setVolume(volume);
      if (!_current(generation)) return;
      if (const {'http', 'https'}.contains(Uri.tryParse(path)?.scheme)) {
        await handler._setNetworkSource(deck, path);
      } else {
        await deck.setFileSource(path);
      }
      if (!_current(generation)) return;
      final duration = await deck.getDuration();
      if (!_current(generation)) return;
      final chained = await handler._player.setNextDeck(deck);
      if (!_current(generation)) {
        if (chained) await handler._player.setNextDeck(null);
        return;
      }
      _prepared = deck;
      safPlayerLyrics.transfer(read, deck);
      deck = null;
      _nextIndex = nextIndex;
      _nextPath = path;
      _nextDuration = duration != null && duration > Duration.zero
          ? duration
          : next.duration;
      _nextVolume = volume;
      _nextIsCopy = isCopy;
      _log.d('Gapless prepared (${chained ? 'native' : 'on completion'})');
    } catch (error) {
      _log.w('Gapless preparation skipped: $error');
    } finally {
      if (lease != null) {
        await PlatformBridge.closeContentUriPlaybackLease(lease.token);
      }
      if (deck != null) await handler._disposeDeck(deck);
      safPlayerLyrics.release(read);
      if (generation == _generation) {
        _preparing = false;
        if (_prepared == null && _queuedDeck == null) {
          _next = null;
          _pins.clear();
        }
      }
      await handler._cleanupPendingResolvedPaths();
    }
  }

  /// Queues [nextCue] on the playing deck when it is the next part of the
  /// file the current CUE track plays, so the file plays on without a seek.
  /// True when that is done or the preparation is stale.
  Future<bool> _continueCueTrack(
    int generation,
    int index,
    int nextIndex,
    CuePlayback nextCue,
  ) async {
    final output = handler._player;
    if (output is! ClipPlaybackDeck) return false;
    final current = await handler._cue.resolve(handler._media[index].source);
    if (!_current(generation) || !identical(output, handler._player)) {
      return true;
    }
    if (current == null ||
        current.audioSource != nextCue.audioSource ||
        output.activeClip != current.clip) {
      return false;
    }
    final next = handler._media[nextIndex];
    // One deck plays both at one volume.
    if (handler._gainFor(next) != handler._gainFor(handler._media[index])) {
      return false;
    }
    final file = nextCue.clip.end == null
        ? await output.inner.getDuration()
        : null;
    if (!_current(generation) || !identical(output, handler._player)) {
      return true;
    }
    _queuedDeck = output;
    _next = next;
    _nextIndex = nextIndex;
    // The deck keeps the file it opened, a SAF copy included.
    _nextPath = handler._activeResolvedPath;
    _nextIsCopy = _nextPath != null;
    _nextDuration = nextCue.clip.lengthIn(file) ?? next.duration;
    _nextVolume = handler._normalizationVolume;
    final queued = output.queueClip(
      nextCue.clip,
      onStarted: () {
        if (generation == _generation && identical(_queuedDeck, output)) {
          unawaited(
            handoff(sourceStarted: true).catchError((Object error) {
              _log.w('Gapless CUE handoff failed: $error');
              return false;
            }),
          );
        }
      },
    );
    if (!queued) {
      _queuedDeck = null;
      _next = null;
      _nextPath = null;
      return false;
    }
    _log.d('Gapless: the next CUE track plays on from the same file');
    return true;
  }

  /// Makes the prepared song current as the current one completes. False
  /// leaves the ordinary transition to the caller.
  Future<bool> handoff({bool sourceStarted = false}) async {
    final queued = _queuedDeck;
    if (sourceStarted != (queued != null)) return false;
    final incoming = queued ?? _prepared;
    final next = _next;
    if (incoming == null || next == null) return false;
    if (!_current(_generation) ||
        _nextIndex >= handler._media.length ||
        !identical(handler._media[_nextIndex], next)) {
      await cancel();
      return false;
    }
    final generation = _generation;
    final playGeneration = handler._playRequestGeneration;
    try {
      // A natively chained deck already plays; this confirms its state.
      if (queued == null) {
        await incoming.resume();
      } else {
        handler._runtime.personalization.finish();
      }
    } catch (error) {
      _log.w('Gapless start failed: $error');
      if (generation == _generation) await cancel();
      return playGeneration != handler._playRequestGeneration;
    }
    // Pause or Next can take over while resume is pending, before that
    // request reaches cancel(). Never promote the stale deck to current.
    if (!_current(generation)) {
      if (generation == _generation) await cancel();
      return playGeneration != handler._playRequestGeneration;
    }
    final outgoing = handler._player;
    final path = _nextPath;
    if (_queuedRead case final read?) {
      safPlayerLyrics.transfer(read, incoming);
      _queuedRead = null;
    }
    // A natively queued start skips the completion that saves the end.
    if (queued != null) {
      handler._saveProgress(handler._current, Duration.zero, finished: true);
    }
    _prepared = null;
    _queuedDeck = null;
    _next = null;
    _pins.clear();
    handler._player = incoming;
    // An index at or before the current one wraps to a new repeat-all pass.
    final index = _nextIndex > handler._index
        ? _nextIndex
        : handler._beginRepeatPass(_nextIndex);
    handler._index = index;
    final current = ++handler._playRequestGeneration;
    handler._serverDiedReloads = 0;
    handler._playbackAutomation.cancelPendingActions();
    handler._recordPlayHistory(index);
    handler._normalizationVolume = _nextVolume;
    handler._activeResolvedPath = _nextIsCopy ? path : null;
    handler._failures.started(next, path);
    handler._pendingRestorePosition = null;
    if (next.kind.isSong) {
      handler._runtime.personalization.begin(_learningTrack(next));
    } else {
      handler._runtime.personalization.finish();
    }
    handler._playbackInstance++;
    handler._covers.publish(
      handler
          ._toMediaItem(next, resolvedSource: _nextIsCopy ? path : null)
          .copyWith(duration: _nextDuration),
    );
    handler._becameCurrent(next);
    handler._covers
      ..fetchFor(next)
      ..fetchAhead();
    handler._lastBroadcastPosition = Duration.zero;
    handler._lastPositionBroadcastAt = null;
    handler._broadcastPosition(Duration.zero, force: true);
    handler._broadcastState(
      playerState: queued != null && incoming.state == PlaybackDeckState.paused
          ? PlaybackDeckState.paused
          : PlaybackDeckState.playing,
    );
    handler._lastPeriodicPersistAt = DateTime.now();
    unawaited(handler._persistSession(position: Duration.zero));
    if (!next.isNetwork) {
      unawaited(handler._recoverEmbeddedArtwork(next, current));
    }
    if (next.source.startsWith('network://')) {
      unawaited(handler._loadNetworkMetadata(next, current));
    }
    unawaited(handler._ensureDurationKnown(next, current));
    unawaited(handler._autoplay.fill());
    _log.d('Gapless transition');
    if (!identical(outgoing, incoming)) await handler._disposeDeck(outgoing);
    await handler._cleanupPendingResolvedPaths();
    return true;
  }

  Future<void> cancel() async {
    _generation++;
    _preparing = false;
    _attempt = null;
    final prepared = _prepared;
    final queued = _queuedDeck;
    final read = _queuedRead;
    _queuedRead = null;
    _prepared = null;
    _queuedDeck = null;
    _next = null;
    _nextPath = null;
    _pins.clear();
    try {
      if (queued is QueuedPlaybackDeck) await queued.clearNextSource();
    } finally {
      if (read != null) safPlayerLyrics.release(read);
    }
    if (prepared == null) return;
    try {
      await handler._player.setNextDeck(null);
    } catch (error) {
      _log.w('Gapless unlink failed: $error');
    }
    await handler._disposeDeck(prepared);
    await handler._cleanupPendingResolvedPaths();
  }

  Future<void> dispose() => cancel();
}
