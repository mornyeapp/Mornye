part of 'music_player_service.dart';

typedef AutoplayLibraryLoader =
    Future<List<PlayableMedia>> Function(PlayableMedia seed);

Future<void> resetAutoplayLearning({MusicPlayerRuntime? runtime}) async {
  final target = runtime ?? musicPlayerRuntime;
  await target.personalization.reset();
  await target.taste.reset();
  await target.ranker.reset();
  await target.suggestionOutcomes.reset();
  final handler = target.handler;
  if (handler == null || handler.isDisposed) return;
  handler._configurePersonalization();
  handler._autoplay.updateMode();
}

AutoplayLearningTrack _learningTrack(PlayableMedia media) =>
    AutoplayLearningTrack(
      source: media.source,
      title: media.title,
      artist: media.artist,
      album: media.album,
      genre: media.genre ?? '',
      duration: media.duration,
    );

/// Bounded database pages keep recommendation work independent of Library
/// size. Downloaded tracks and most scanned sources are local files; songs
/// of a network Library, a paired phone's included, join while their host
/// can be reached. In a large Library, look up the seed's genre or theme
/// as well as sampling across the Library so a small genre can be found.
@visibleForTesting
Future<List<PlayableMedia>> loadAutoplayLibrary(
  PlayableMedia seed,
  MusicPlayerRuntime runtime,
) async {
  const pages = 8, pageSize = 48;
  final database = runtime.dependencies.libraryDatabase;
  final includeLocal = runtime.settings.localLibraryEnabled;
  final query = QueueLibraryDbQuery(includeLocal: includeLocal);
  final count = (await database.getQueueCounts(query)).allTrackCount;
  final random = Random();
  final whole = count <= pages * pageSize;
  final lookUpMood = !whole && runtime.settings.autoplayRandomness < 1;
  final christmas = lookUpMood ? _christmasTerm(seed) : null;
  final tag = normalizeLookupText(seed.genre);
  final genreTags = christmas == null
      ? {if (tag.isNotEmpty) tag, ..._autoplayGenres(tag)}
      : {
          'christmas',
          'holiday',
          'holidays',
          if (_christmasWords.hasMatch(tag)) tag,
        };
  final rows = [
    if (lookUpMood && genreTags.isNotEmpty)
      ...await database.getQueueTrackPage(
        QueueLibraryDbQuery(
          includeLocal: includeLocal,
          genreTags: genreTags.take(8).toList(),
          limit: pageSize,
        ),
      ),
    if (christmas != null)
      for (final term in {'christmas', christmas})
        ...await database.getQueueTrackPage(
          QueueLibraryDbQuery(
            includeLocal: includeLocal,
            searchQuery: term,
            limit: pageSize,
          ),
        ),
    if (seed.artist.trim().isNotEmpty)
      ...await database.getQueueTrackPage(
        QueueLibraryDbQuery(
          includeLocal: includeLocal,
          searchQuery: seed.artist,
          limit: 32,
        ),
      ),
    for (var page = 0; page < (whole ? 1 : pages); page++)
      ...await database.getQueueTrackPage(
        QueueLibraryDbQuery(
          includeLocal: includeLocal,
          // One page from each eighth of the Library.
          offset: whole
              ? 0
              : min(
                  count - pageSize,
                  count * page ~/ pages + random.nextInt(count ~/ pages),
                ),
          limit: whole ? pages * pageSize : pageSize,
        ),
      ),
  ];
  final result = <PlayableMedia>[];
  final seen = <String>{};
  // One answer per network host.
  final reachable = <String, Future<bool>>{};
  Future<bool> networkReachable(String source) =>
      reachable.putIfAbsent(Uri.tryParse(source)?.host ?? '', () async {
        try {
          return await runtime.dependencies.networkSourceReachable(source);
        } catch (_) {
          return false;
        }
      });
  for (final row in rows) {
    final data = (row['item'] as Map).cast<String, dynamic>();
    if (!seen.add(data['id'] as String)) continue;
    final source = data['filePath'] as String? ?? '';
    if (source.isEmpty) continue;
    // Do not interpret remote URLs as streamable Library items.
    if (source.startsWith('http://') || source.startsWith('https://')) continue;
    if (source.startsWith('network://')) {
      if (!await networkReachable(source)) continue;
    } else if (!source.startsWith('content://') &&
        !await File(source).exists()) {
      continue;
    }
    final cover = data['coverPath'] as String? ?? data['coverUrl'] as String?;
    final seconds = readPositiveInt(data['duration']);
    result.add(
      PlayableMedia(
        id: data['id'] as String,
        source: source,
        title: data['trackName'] as String? ?? '',
        artist: data['artistName'] as String? ?? '',
        album: data['albumName'] as String? ?? '',
        genre: data['genre'] as String?,
        artUri: cover == null ? null : normalizeArtUri(cover),
        duration: seconds == null ? null : Duration(seconds: seconds),
        bitDepth: readPositiveInt(data['bitDepth']),
        sampleRate: readPositiveInt(data['sampleRate']),
        bitrate: readPositiveInt(data['bitrate']),
        format: data['format'] as String?,
      ),
    );
  }
  return result;
}

final _autoplayGenreSeparators = RegExp(r'[,;/|&\x00]');

/// The genres of a tag such as `Pop; Dance/Electronic`, normalized.
Set<String> _autoplayGenres(String? value) => {
  for (final part in (value ?? '').split(_autoplayGenreSeparators))
    if (normalizeLookupText(part) case final genre when genre.isNotEmpty) genre,
};

// Seasonal albums are often tagged simply as Pop or Jazz. Only treat
// "Holiday" as a genre: many unrelated songs and albums have that title.
final _christmasWords = RegExp(
  r'\b(christmas(?:time)?|x[ -]?mas|natal|navidad|no[ëe]l|weihnachten|'
  r'jingle bells?|silent night|o holy night|deck the halls|malam kudus|'
  r'carol of the bells)\b',
  caseSensitive: false,
);

String? _christmasTerm(PlayableMedia song) {
  for (final text in [song.genre ?? '', song.album, song.title]) {
    final match = _christmasWords.firstMatch(text);
    if (match != null) return match[0]!.toLowerCase();
  }
  final genres = _autoplayGenres(song.genre);
  return genres.contains('holiday') || genres.contains('holidays')
      ? 'christmas'
      : null;
}

/// Songs that play between two by one artist, while other artists fit.
const _autoplayArtistGap = 4;

/// The latest songs, newest weighing most, that set the session's genres.
const _autoplaySessionWindow = 12;

/// A song autoplay picked, with the parts of its score: what the ranking
/// learns to weigh from the songs the listener keeps or skips. Each part is
/// in score points before its weight: `genre`, `artist` and `album` (the
/// seed's), `preference` (learned), `novelty` and `fatigue` (of the artist
/// in this session), and `signal:<name>` and `follow:<name>` per signal.
typedef AutoplayPick = ({PlayableMedia media, Map<String, double> parts});

/// Picks songs like [rankAutoplayTracks], without their score parts.
List<PlayableMedia> selectAutoplayTracks({
  required PlayableMedia seed,
  required List<PlayableMedia> candidates,
  required List<PlayableMedia> upcoming,
  required List<PlayableMedia> recent,
  required Set<String> dismissedSources,
  required Random random,
  List<PlayableMedia> recentChoices = const [],
  Map<String, int> history = const {},
  double randomness = 0,
  int limit = 6,
  double Function(PlayableMedia)? preferenceAdjustment,
  double Function(PlayableMedia)? exploration,
  List<AutoplaySignal> signals = const [],
  Map<String, double> weights = const {},
}) => [
  for (final pick in rankAutoplayTracks(
    seed: seed,
    candidates: candidates,
    upcoming: upcoming,
    recent: recent,
    dismissedSources: dismissedSources,
    random: random,
    recentChoices: recentChoices,
    history: history,
    randomness: randomness,
    limit: limit,
    preferenceAdjustment: preferenceAdjustment,
    exploration: exploration,
    signals: signals,
    weights: weights,
  ))
    pick.media,
];

/// Rank once per refill, so the visible queue is the actual playback order.
/// Songs score by how well their genres fit the listening session (the
/// seed, the songs before it and the queued ones, newest weighing most),
/// with optional local learning on top. Artists heard or queued lately lose
/// priority, an artist does not return within [_autoplayArtistGap] songs or
/// twice in one refill while others fit, and songs of a picked album lose
/// priority, so a favorite artist cannot take over the queue. [signals] add
/// what metadata cannot tell, such as how well a song follows the one before.
/// [exploration] adds a sampled bonus for trying artists, and [weights]
/// multiply the score parts by name (1 when absent). [recentChoices] keeps
/// played and suggested songs out of fresh picks across queue replacements,
/// without making an earlier queue's genres part of the current session.
/// With low [randomness], rotation favors fresh songs among those that fit
/// the music. A good match from further back in [history] can beat an
/// unrelated fresh song. Increasing randomness widens the range of fits.
/// A curated mix supplies its own musical context and can opt out.
List<AutoplayPick> rankAutoplayTracks({
  required PlayableMedia seed,
  required List<PlayableMedia> candidates,
  required List<PlayableMedia> upcoming,
  required List<PlayableMedia> recent,
  required Set<String> dismissedSources,
  required Random random,
  List<PlayableMedia> recentChoices = const [],
  Map<String, int> history = const {},
  double randomness = 0,
  int limit = 6,
  double Function(PlayableMedia)? preferenceAdjustment,
  double Function(PlayableMedia)? exploration,
  List<AutoplaySignal> signals = const [],
  Map<String, double> weights = const {},
  bool followSessionMood = true,
}) {
  final variety = autoplayRandomnessFromJson(randomness);
  final matchMood = followSessionMood && variety < 1;
  double weighted(Map<String, double> parts) {
    var total = 0.0;
    for (final MapEntry(:key, :value) in parts.entries) {
      total += (weights[key] ?? 1) * value;
    }
    return total;
  }

  String normalized(String? value) => normalizeLookupText(value);
  String songKey(PlayableMedia item) =>
      '${normalized(item.artist)}|${normalized(item.title)}';
  final sources = {
    seed.source,
    ...upcoming.map((item) => item.source),
    ...dismissedSources,
  };
  final songs = {songKey(seed), ...upcoming.map(songKey)};
  final seedArtist = normalized(seed.artist);
  final seedAlbum = normalized(seed.album);
  final recentSources = <String, int>{};
  final recentSongs = <String, int>{};
  final seenRecently = [...recentChoices, ...recent];
  for (var i = 0; i < seenRecently.length; i++) {
    recentSources[seenRecently[i].source] = i;
    recentSongs[songKey(seenRecently[i])] = i;
  }

  // The session in playback order: history, the seed (often its last entry
  // already), then the queued songs the picks follow.
  final session = <PlayableMedia>[];
  for (final item in [...recent, seed, ...upcoming]) {
    if (session.isEmpty || session.last.source != item.source) {
      session.add(item);
    }
  }
  final lastGenres = _autoplayGenres(session.last.genre);
  final christmas = matchMood && _christmasTerm(session.last) != null;
  final latestRemembered = history.values.fold(-1, max);
  final genreWeights = <String, double>{};
  var genreTotal = 0.0;
  // Songs back from the session's end, and plays, of each artist.
  final artistDistance = <String, int>{};
  final artistPlays = <String, int>{};
  for (var back = 0; back < session.length; back++) {
    final item = session[session.length - 1 - back];
    final artist = normalized(item.artist);
    if (artist.isNotEmpty) {
      artistDistance.putIfAbsent(artist, () => back);
      artistPlays[artist] = (artistPlays[artist] ?? 0) + 1;
    }
    if (back >= _autoplaySessionWindow) continue;
    final genres = _autoplayGenres(item.genre);
    if (genres.isEmpty) continue;
    final weight = pow(0.75, back).toDouble();
    genreTotal += weight;
    for (final genre in genres) {
      genreWeights[genre] = (genreWeights[genre] ?? 0) + weight / genres.length;
    }
  }

  final eligible = <PlayableMedia>[];
  for (final item in candidates) {
    if (item.source.trim().isEmpty ||
        item.source.startsWith('http://') ||
        item.source.startsWith('https://') ||
        !sources.add(item.source) ||
        !songs.add(songKey(item))) {
      continue;
    }
    eligible.add(item);
  }
  for (final signal in signals) {
    signal.prepare(session, eligible);
  }

  final scored =
      <
        ({
          PlayableMedia item,
          double score,
          int played,
          int songsSince,
          double continuity,
          String artist,
          String album,
          Map<String, double> parts,
        })
      >[];
  for (final item in eligible) {
    final key = songKey(item);
    final artist = normalized(item.artist);
    final album = normalized(item.album);
    final parts = <String, double>{};
    final genres = _autoplayGenres(item.genre);
    var continuity = 0.0;
    if (genreTotal > 0) {
      var fit = 0.0;
      for (final genre in genres) {
        fit += genreWeights[genre] ?? 0;
      }
      final sessionFit = 6.0 * min(1.0, fit / genreTotal);
      parts['genre'] = sessionFit;
      if (matchMood && genres.isNotEmpty) {
        // An unknown genre is neutral. A deliberate change of music at
        // the end of the queue should outweigh the preceding session.
        final lastFit = genres.any(lastGenres.contains) ? 6.0 : 0.0;
        continuity =
            (lastGenres.isEmpty
                ? sessionFit
                : 0.75 * lastFit + 0.25 * sessionFit) -
            3;
      }
    }
    if (christmas && _christmasTerm(item) != null) {
      parts['christmas'] = 10;
      continuity += 10;
    }
    if (seedArtist.isNotEmpty && seedArtist == artist) parts['artist'] = 2;
    if (seedAlbum.isNotEmpty && seedAlbum == album) parts['album'] = 1;
    if (preferenceAdjustment != null) {
      final preference = preferenceAdjustment(item);
      parts['preference'] = preference;
      // A transition the listener repeatedly chooses can bridge genres,
      // without letting a favorite override a much larger musical gap.
      continuity += 0.25 * preference.clamp(-8.0, 8.0);
    }
    for (final signal in signals) {
      parts['signal:${signal.name}'] = signal.score(item);
    }
    var score = random.nextDouble() * (1.5 + 40 * variety);
    if (exploration != null) score += (1 - variety) * exploration(item);
    // Match the latest source OR normalized song occurrence without walking
    // the entire listening history again for every candidate.
    final remembered = max(
      history[AutoplayHistory.sourceKey(item)] ?? -1,
      history[AutoplayHistory.songKey(item)] ?? -1,
    );
    final inSession = max(
      recentSources[item.source] ?? -1,
      recentSongs[key] ?? -1,
    );
    final played = remembered >= 0
        ? remembered
        : inSession >= 0
        ? history.length + inSession
        : -1;
    if (played < 0 && artist.isNotEmpty) {
      final distance = artistDistance[artist];
      if (distance == null) {
        // An artist the session has not reached yet.
        parts['novelty'] = 1;
      } else {
        parts['fatigue'] =
            -6 * pow(0.7, distance) - 1.5 * min(4, artistPlays[artist]!);
      }
    }
    scored.add((
      item: item,
      score: score + (1 - variety) * weighted(parts),
      played: played,
      songsSince: min(
        remembered < 0 ? _autoplaySessionWindow : latestRemembered - remembered,
        inSession < 0
            ? _autoplaySessionWindow
            : seenRecently.length - 1 - inSession,
      ),
      continuity: continuity + (parts['signal:sound'] ?? 0),
      artist: artist,
      album: album,
      parts: parts,
    ));
  }

  final selected = <AutoplayPick>[];
  // The artists that played last, newest at the end.
  final latest = [for (final item in session) normalized(item.artist)];
  final picked = <String>{};
  final pickedAlbums = <String, int>{};
  // The song the next pick follows.
  PlayableMedia? before = session.isEmpty ? null : session.last;
  while (selected.length < limit && scored.isNotEmpty) {
    final previous = latest.isEmpty ? '' : latest.last;
    final spaced = {
      ...latest.skip(max(0, latest.length - (_autoplayArtistGap - 1))),
      ...picked,
    };
    final follows = before;
    final totals = [
      for (final entry in scored)
        entry.score - (pickedAlbums[entry.album] ?? 0) * 3 * (1 - variety),
    ];
    final fits = [
      if (matchMood)
        for (final entry in scored) entry.continuity,
    ];
    // How each candidate follows the song before it, per signal.
    final transitions = [
      for (final signal in signals)
        follows == null
            ? null
            : [for (final entry in scored) signal.follow(follows, entry.item)],
    ];
    for (var s = 0; s < signals.length; s++) {
      final values = transitions[s];
      if (values == null) continue;
      final weight =
          (1 - variety) * (weights['follow:${signals[s].name}'] ?? 1);
      for (var i = 0; i < scored.length; i++) {
        totals[i] += weight * values[i];
        if (matchMood && signals[s].name == 'sound') fits[i] += values[i];
      }
    }
    int? best;
    // Rotate within musical reach of the best available transition. The
    // slider gradually opens that range to the whole pool. A recent play
    // or suggestion cannot displace a fresh track just for fitting better.
    var pool = [for (var i = 0; i < scored.length; i++) i];
    if (matchMood) {
      final longestRest = scored.map((entry) => entry.songsSince).reduce(max);
      // A small library may all have played lately. Relax the usual
      // twelve-song break to three, or the longest break available.
      final rest = longestRest >= _autoplaySessionWindow
          ? _autoplaySessionWindow
          : min(3, longestRest);
      final rested = pool.where((i) => scored[i].songsSince >= rest);
      final bestFit = rested.map((i) => fits[i]).reduce(max);
      final floor = bestFit - 3 / (1 - variety);
      pool = rested.where((i) => fits[i] >= floor).toList();
    }
    final ages = {for (final i in pool) scored[i].played}.toList()..sort();
    final oldest = ages.first;
    final cutoff = oldest < 0
        ? oldest
        : ages[((ages.length - 1) * variety).round()];
    // Artists spaced apart first, then only not twice in a row, then the
    // best of what is left.
    for (final rule in [
      spaced,
      {previous},
      const <String>{},
    ]) {
      for (final i in pool) {
        final entry = scored[i];
        if (entry.played > cutoff) continue;
        if (entry.artist.isNotEmpty && rule.contains(entry.artist)) continue;
        if (best == null || totals[i] > totals[best]) best = i;
      }
      if (best != null) break;
    }
    final next = scored.removeAt(best!);
    selected.add((
      media: next.item,
      parts: {
        ...next.parts,
        for (var s = 0; s < signals.length; s++)
          if (transitions[s] case final values?)
            'follow:${signals[s].name}': values[best],
      },
    ));
    before = next.item;
    latest.add(next.artist);
    if (next.artist.isNotEmpty) picked.add(next.artist);
    // Songs of one album, such as a compilation's, stay apart too.
    if (next.album.isNotEmpty) {
      pickedAlbums.update(next.album, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  return selected;
}

class _MusicAutoplay {
  _MusicAutoplay(this.handler, this.loadLibrary, this.history);

  final MusicPlayerHandler handler;
  final AutoplayLibraryLoader loadLibrary;
  final AutoplayHistory history;
  final Set<String> _dismissed = {};
  Future<void>? _pending;
  int _generation = 0;
  (String, int)? _attempt;

  bool get enabled =>
      handler._settings.autoplay &&
      handler._pendingQueue == null &&
      handler._repeatMode == AudioServiceRepeatMode.none;

  int get manualInsertIndex {
    for (var i = handler._index + 1; i < handler._media.length; i++) {
      if (handler._media[i].autoplay) return i;
    }
    return handler._media.length;
  }

  void reset() {
    _generation++;
    _pending = null;
    _attempt = null;
    _dismissed.clear();
  }

  void dismiss(PlayableMedia item) => _dismissed.add(item.source);

  /// Takes back [dismiss] for a song the listener put back.
  void allow(PlayableMedia item) => _dismissed.remove(item.source);

  // Queue resets and shuffle must not erase which songs were just offered.
  void remember(PlayableMedia item) {
    history.remember(item);
    unawaited(history.flush());
  }

  void updateMode() {
    reset();
    // Never remove the song already playing or a manually queued song.
    // Refresh suggestions when the enabled Library sources change too.
    for (var i = handler._media.length - 1; i > handler._index; i--) {
      if (handler._media[i].autoplay) {
        handler.removeQueuedItem(handler._queueItems[i]);
      }
    }
    _dismissed.clear();
    if (enabled) unawaited(fill());
  }

  /// Whether [fill] would start a refill now. Keep in step with the early
  /// returns of [fill].
  bool get wouldFill {
    final index = handler._index;
    final media = handler._media;
    return enabled &&
        !handler._disposed &&
        index >= 0 &&
        index < media.length &&
        media[index].kind.isSong &&
        media.length - index - 1 < 3 &&
        _pending == null &&
        _attempt != (media[index].source, handler._sessionQueueRevision);
  }

  Future<void> fill() async {
    if (!enabled ||
        handler._disposed ||
        handler._index < 0 ||
        handler._index >= handler._media.length) {
      return;
    }
    if (handler._media.length - handler._index - 1 >= 3) return;
    final pending = _pending;
    if (pending != null) return pending;
    final seed = handler._media[handler._index];
    // Songs never follow, nor take their cue from, a station, an episode
    // or an audiobook file.
    if (!seed.kind.isSong) return;
    final attempt = (seed.source, handler._sessionQueueRevision);
    if (_attempt == attempt) return;
    _attempt = attempt;
    final operation = _fill(seed, _generation);
    _pending = operation;
    try {
      await operation;
    } finally {
      if (identical(_pending, operation)) _pending = null;
    }
  }

  /// What the refill knows beyond metadata, loaded beside its candidates.
  Future<List<AutoplaySignal>> _loadSignals(
    List<PlayableMedia> candidates,
  ) async {
    // The songs ranking takes as the session: history, then the current
    // song and the queued ones.
    final media = handler._media;
    final session = [
      for (final i in [...handler._playHistory, handler._index])
        if (i >= 0 && i < media.length && media[i].kind.isSong) media[i],
      if (handler._index >= 0)
        ...media.skip(handler._index + 1).where((item) => item.kind.isSong),
    ];
    final runtime = handler._runtime;
    final (sound, taste) = await (
      // Only the latest songs set the session's sound.
      runtime.songAnalysis.loadSignal(
        session: session.skip(max(0, session.length - 16)),
        candidates: candidates,
      ),
      // What the listener plays with the session's songs, while learning
      // is on.
      runtime.personalization.enabled
          ? runtime.taste.signal(session, candidates)
          : Future<AutoplaySignal?>.value(),
    ).wait;
    return [?sound, ?taste];
  }

  Future<void> _fill(PlayableMedia seed, int generation) async {
    try {
      final tail = handler._media.last;
      await history.load();
      final candidates = await loadLibrary(tail.kind.isSong ? tail : seed);
      final signals = await _loadSignals(candidates);
      if (!enabled ||
          handler._disposed ||
          generation != _generation ||
          handler._index < 0 ||
          handler._media.last.source != tail.source) {
        return;
      }
      // Re-check the live queue after I/O: quick skips and manual additions
      // must not duplicate entries or replace the user's selected track.
      final current = handler._media[handler._index];
      if (!current.kind.isSong) return;
      final upcoming = handler._media.skip(handler._index + 1).toList();
      if (upcoming.length >= 3) return;
      final recent = handler._playHistory
          .where((i) => i >= 0 && i < handler._media.length)
          .map((i) => handler._media[i])
          .where((item) => item.kind.isSong)
          .toList();
      final runtime = handler._runtime;
      final learning = runtime.personalization.enabled;
      final model = runtime.personalization.rankingSnapshot;
      // How much each part of a score counts for this listener, once that
      // ranks their recent songs better than the starting weights.
      final weights = learning
          ? runtime.ranker.weights
          : const <String, double>{};
      final revision = handler._sessionQueueRevision;
      final remembered = history.snapshot();
      final randomness = handler._settings.autoplayRandomness;
      List<AutoplayPick> ordinaryRanking() => rankAutoplayTracks(
        seed: current,
        candidates: candidates,
        upcoming: upcoming,
        recent: recent,
        dismissedSources: _dismissed,
        random: handler._random,
        history: remembered,
        randomness: randomness,
        limit: 6 - upcoming.length,
      );
      List<AutoplayPick> selected;
      if (model == null && signals.isEmpty && weights.isEmpty) {
        selected = ordinaryRanking();
      } else {
        try {
          selected = await compute(
            _rankPersonalizedAutoplay,
            _AutoplayRanking(
              seed: current,
              candidates: candidates,
              upcoming: upcoming,
              recent: recent,
              history: remembered,
              randomness: randomness,
              dismissed: Set<String>.of(_dismissed),
              model: model,
              signals: signals,
              weights: weights,
              randomSeed: handler._random.nextInt(1 << 31),
              at: DateTime.now(),
              output: runtime.personalization.output,
              limit: 6 - upcoming.length,
            ),
            debugLabel: 'autoplay-ranking',
          );
        } catch (error) {
          _log.w(
            'Personalized ranking unavailable; using ordinary autoplay: $error',
          );
          selected = ordinaryRanking();
        }
      }
      // The worker must not publish suggestions for an obsolete queue/seed.
      if (!enabled ||
          handler._disposed ||
          generation != _generation ||
          revision != handler._sessionQueueRevision ||
          handler._index < 0 ||
          handler._index >= handler._media.length ||
          handler._media[handler._index].source != current.source) {
        return;
      }
      if (selected.isEmpty) return;
      for (final pick in selected) {
        remember(pick.media);
      }
      // How the listener takes each pick teaches the weights.
      if (learning) {
        for (final pick in selected) {
          runtime.ranker.remember(pick.media.source, pick.parts);
        }
      }
      final additions = [
        for (final pick in selected)
          PlayableMedia.fromJson({...pick.media.toJson(), 'autoplay': true})!,
      ];
      final queueItems = additions.map(handler._toMediaItem).toList();
      handler._media.addAll(additions);
      handler._queueItems.addAll(queueItems);
      handler._originalQueueOrder?.addAll(queueItems);
      handler._markSessionQueueChanged();
      handler.queue.add(List.unmodifiable(handler._queueItems));
      unawaited(
        handler._persistSession(position: handler.playbackState.value.position),
      );
    } catch (error) {
      _log.w('Could not prepare Library Autoplay: $error');
    }
  }
}

/// Metadata, a frozen 64 KiB model, plain-data signals and weights only,
/// never the player or runtime.
class _AutoplayRanking {
  const _AutoplayRanking({
    required this.seed,
    required this.candidates,
    required this.upcoming,
    required this.recent,
    required this.history,
    required this.randomness,
    required this.dismissed,
    required this.model,
    required this.signals,
    required this.weights,
    required this.randomSeed,
    required this.at,
    required this.output,
    required this.limit,
  });

  final PlayableMedia seed;
  final List<PlayableMedia> candidates, upcoming, recent;
  final Map<String, int> history;
  final double randomness;
  final Set<String> dismissed;
  final AutoplayPreferenceModel? model;
  final List<AutoplaySignal> signals;
  final Map<String, double> weights;
  final int randomSeed;
  final DateTime at;
  final AutoplayOutput output;
  final int limit;
}

List<AutoplayPick> _rankPersonalizedAutoplay(_AutoplayRanking input) {
  final model = input.model;
  final learningSeed = _learningTrack(input.seed);
  final random = Random(input.randomSeed);
  final exploration = model?.explore(Random(random.nextInt(1 << 31)));
  return rankAutoplayTracks(
    seed: input.seed,
    candidates: input.candidates,
    upcoming: input.upcoming,
    recent: input.recent,
    history: input.history,
    randomness: input.randomness,
    dismissedSources: input.dismissed,
    random: random,
    limit: input.limit,
    preferenceAdjustment: model == null
        ? null
        : (track) => model.rankAdjustment(
            _learningTrack(track),
            previous: learningSeed,
            at: input.at,
            output: input.output,
          ),
    exploration: exploration == null
        ? null
        : (track) => exploration.adjustment(_learningTrack(track)),
    signals: input.signals,
    weights: input.weights,
  );
}
