part of 'media_library_browser.dart';

/// Radio, podcasts and audiobooks as media browsers show them, while the
/// app shows its Radio destination: a tab for Radio and one for Podcasts,
/// which holds the audiobooks too. Without shows that tab is Audiobooks.
class _SpokenBrowser {
  _SpokenBrowser(
    this._browser, {
    required this.radio,
    required this.podcasts,
    required this.audiobooks,
    required this.progress,
  });

  final MediaLibraryBrowser _browser;
  final RadioDatabase radio;
  final PodcastDatabase podcasts;
  final AudiobookDatabase audiobooks;
  final MediaProgressStore progress;

  /// The most items a Continue group lists.
  static const _continueLimit = 10;
  static const _newLimit = 10;

  // Completion keys of androidx.media.utils.MediaConstants.
  static const _statusKey = 'android.media.extra.PLAYBACK_STATUS';
  static const _percentKey =
      'androidx.media.MediaItem.Extras.COMPLETION_PERCENTAGE';

  AppLocalizations get _l10n => _browser.strings();

  bool get _shown => _browser.showsSpoken();

  Future<List<MediaItem>> tabs() async {
    if (!_shown) return const [];
    final (favorites, recents, shows, books) = await (
      radio.favorites(),
      radio.recents(),
      podcasts.shows(),
      audiobooks.books(),
    ).wait;
    return [
      if (favorites.isNotEmpty || recents.isNotEmpty)
        MediaItem(
          id: MediaLibraryBrowser.radioId,
          title: _l10n.navRadio,
          artUri: MediaLibraryBrowser._tabIcon('radio'),
          playable: false,
        ),
      if (shows.isNotEmpty)
        MediaItem(
          id: MediaLibraryBrowser.podcastsId,
          title: _l10n.podcastTitle,
          artUri: MediaLibraryBrowser._tabIcon('podcasts'),
          playable: false,
          extras: MediaLibraryBrowser._gridChildren,
        )
      else if (books.isNotEmpty)
        _booksFolder(icon: MediaLibraryBrowser._tabIcon('audiobooks')),
    ];
  }

  /// The folder of every audiobook, as a tab with an [icon] or in a [group].
  MediaItem _booksFolder({Uri? icon, String? group}) => MediaItem(
    id: MediaLibraryBrowser.audiobooksId,
    title: _l10n.audiobookTitle,
    artUri: icon,
    playable: false,
    extras: {
      ...MediaLibraryBrowser._gridPlayable,
      ...?MediaLibraryBrowser._group(group),
    },
  );

  /// Episodes and books started and not finished, the latest heard first,
  /// for Home.
  Future<List<MediaItem>> continueItems() async {
    if (!_shown) return const [];
    final shows = {for (final show in await podcasts.shows()) show.id: show};
    final (episodes, books) = await (_unfinishedEpisodes(shows), _books()).wait;
    final downloaded = await _withFiles([
      for (final (record, _, _) in episodes) record,
    ]);
    final group = _l10n.homeContinueListening;
    final items = [
      for (final (record, show, stored) in episodes)
        (
          at: stored.updatedAt,
          item: _episodeItem(
            record.episode,
            show,
            const {'list': 'continue'},
            stored: stored,
            subtitle: _timeLeft(stored) ?? show.title,
            downloaded: downloaded.contains(record.id),
            group: group,
          ),
        ),
      for (final (book, heard) in _started(books))
        (
          at: _heardAt(heard),
          item: _bookItem(
            book,
            heard,
            'continue',
            subtitle: heard.total > Duration.zero
                ? spokenTimeLeft(_l10n, heard.remaining)
                : null,
            group: group,
          ),
        ),
    ]..sort((a, b) => b.at.compareTo(a.at));
    return [for (final entry in items.take(_continueLimit)) entry.item];
  }

  /// "24 min left" for an episode of a known length.
  String? _timeLeft(MediaProgress stored) => stored.duration > Duration.zero
      ? spokenTimeLeft(_l10n, stored.remaining)
      : null;

  // Radio.

  /// The saved stations, then the recent ones not saved, as the Radio page
  /// lists them.
  Future<(List<RadioStation>, List<RadioStation>)> _stations() async {
    final (favorites, recents) = await (
      radio.favorites(),
      radio.recents(),
    ).wait;
    final saved = {for (final station in favorites) station.id};
    return (
      favorites,
      [
        for (final station in recents)
          if (!saved.contains(station.id)) station,
      ],
    );
  }

  MediaItem _stationItem(RadioStation station, String list, {String? group}) {
    final playable = station.toPlayable();
    return MediaItem(
      id: MediaLibraryBrowser._id('station', {'list': list, 'id': station.id}),
      title: station.name,
      artist: station.country.isEmpty ? null : station.country,
      artUri: _browser._browserArt(playable.artUri),
      extras: MediaLibraryBrowser._group(group),
    );
  }

  Future<List<MediaItem>> stationItems() async {
    if (!_shown) return const [];
    final (favorites, recents) = await _stations();
    return [
      for (final station in favorites)
        _stationItem(station, 'favorites', group: _l10n.radioYourStations),
      for (final station in recents)
        _stationItem(station, 'recent', group: _l10n.radioRecentlyPlayed),
    ];
  }

  /// The stations of the list one was chosen from, so Next and Previous
  /// change station as on the Radio page.
  Future<BrowserQueue?> _stationQueue(Map<String, String> query) async {
    final (favorites, recents) = await _stations();
    final list = switch (query['list']) {
      'favorites' => favorites,
      'recent' => recents,
      _ => [...favorites, ...recents],
    };
    final index = list.indexWhere((station) => station.id == query['id']);
    if (index < 0) return null;
    _noteStation(list[index]);
    return (
      items: [for (final station in list) station.toPlayable()],
      index: index,
      shuffle: false,
    );
  }

  void _noteStation(RadioStation station) {
    final note = _browser.onStation ?? radio.recordRecent;
    unawaited(
      note(station).catchError((Object error) {
        // Only the recent stations miss it.
      }),
    );
  }

  // Podcasts.

  Map<String, dynamic> _completion(MediaProgress? stored) => {
    _statusKey: stored == null || !stored.started
        ? 0
        : (stored.finished ? 2 : 1),
    if (stored != null && stored.started && !stored.finished)
      _percentKey: stored.fraction,
  };

  MediaItem _showItem(PodcastShow show, {String? group}) => MediaItem(
    id: MediaLibraryBrowser._id('show', {'id': show.id}),
    title: show.title,
    artist: show.author.isEmpty ? null : show.author,
    artUri: _browser._browserArt(show.imageUrl),
    playable: false,
    extras: MediaLibraryBrowser._group(group),
  );

  MediaItem _episodeItem(
    PodcastEpisode episode,
    PodcastShow show,
    Map<String, String> query, {
    MediaProgress? stored,
    String? subtitle,
    bool downloaded = false,
    String? group,
  }) => MediaItem(
    id: MediaLibraryBrowser._id('episode', {...query, 'id': episode.id}),
    title: episode.title,
    artist: subtitle ?? show.title,
    duration: episode.duration,
    artUri: _browser._browserArt(episode.imageUrl ?? show.imageUrl),
    extras: {
      ...?MediaLibraryBrowser._group(group),
      ..._completion(stored),
      if (episode.explicit) MediaLibraryBrowser._explicitKey: 1,
      if (downloaded)
        MediaLibraryBrowser._downloadKey: MediaLibraryBrowser._downloaded,
    },
  );

  /// Started and unfinished episodes of followed shows, the latest heard
  /// first, as Home lists them.
  Future<List<(PodcastEpisodeRecord, PodcastShow, MediaProgress)>>
  _unfinishedEpisodes(Map<String, PodcastShow> shows) async {
    final stored = await progress.unfinished(
      kind: MediaKind.episode,
      limit: _continueLimit,
    );
    final records = {
      for (final record in await podcasts.episodesByIds([
        for (final entry in stored) entry.mediaId,
      ]))
        record.id: record,
    };
    return [
      for (final entry in stored)
        if (records[entry.mediaId] case final record?)
          if (shows[record.episode.showId] case final show?)
            (record, show, entry),
    ];
  }

  /// The newest episodes of followed shows that nobody started yet.
  Future<List<(PodcastEpisodeRecord, PodcastShow)>> _newEpisodes(
    Map<String, PodcastShow> shows,
  ) async {
    if (shows.isEmpty) return const [];
    final records = await podcasts.latest();
    final stored = await progress.forCollections({
      for (final record in records) record.episode.showId,
    });
    return [
      for (final record in records)
        if (shows[record.episode.showId] case final show?)
          if (!(stored[show.id]?[record.id]?.started ?? false)) (record, show),
    ].take(_newLimit).toList(growable: false);
  }

  /// Unfinished episodes, new ones, the shows, then the audiobooks. When all
  /// of it takes more than one page, the books are one folder before the shows.
  Future<List<MediaItem>> podcastItems() async {
    if (!_shown) return const [];
    final shows = await podcasts.shows();
    final byId = {for (final show in shows) show.id: show};
    final (unfinished, newest, books) = await (
      _unfinishedEpisodes(byId),
      _newEpisodes(byId),
      _books(),
    ).wait;
    final downloaded = await _withFiles([
      for (final (record, _, _) in unfinished) record,
      for (final (record, _) in newest) record,
    ]);
    final fits =
        unfinished.length + newest.length + shows.length + books.length <=
        MediaLibraryBrowser._itemsPerFolder;
    return [
      for (final (record, show, stored) in unfinished)
        _episodeItem(
          record.episode,
          show,
          const {'list': 'continue'},
          stored: stored,
          subtitle: switch (_timeLeft(stored)) {
            final left? => '${show.title} · $left',
            null => null,
          },
          downloaded: downloaded.contains(record.id),
          group: _l10n.podcastContinueListening,
        ),
      for (final (record, show) in newest)
        _episodeItem(
          record.episode,
          show,
          const {'list': 'new'},
          subtitle: switch (record.episode.duration) {
            final length? when length > Duration.zero =>
              '${show.title} · ${spokenLength(_l10n, length)}',
            _ => null,
          },
          downloaded: downloaded.contains(record.id),
          group: _l10n.homeSectionNewEpisodes,
        ),
      if (!fits && books.isNotEmpty) _booksFolder(group: _l10n.audiobookTitle),
      for (final show in shows) _showItem(show, group: _l10n.podcastYourShows),
      if (fits)
        for (final (book, heard) in [
          ..._started(books),
          for (final entry in books)
            if (!entry.$2.inProgress) entry,
        ])
          _bookItem(book, heard, 'all', group: _l10n.audiobookTitle),
    ];
  }

  /// [showId]'s episodes, the newest first, with the downloaded file each
  /// plays from.
  Future<(PodcastShow, List<PodcastEpisodeRecord>)?> _episodes(
    String showId,
  ) async {
    final show = await podcasts.show(showId);
    if (show == null) return null;
    final records = await podcasts.episodesOf(
      showId,
      limit: MediaLibraryBrowser.listLimit,
    );
    return (show, records);
  }

  Future<List<MediaItem>> episodeItems(String showId) async {
    if (!_shown) return const [];
    final found = await _episodes(showId);
    if (found == null) return const [];
    final (show, records) = found;
    final (stored, downloaded) = await (
      progress.forCollection(showId),
      _withFiles(records),
    ).wait;
    return [
      for (final record in records)
        _episodeItem(
          record.episode,
          show,
          {'show': showId},
          stored: stored[record.id],
          downloaded: downloaded.contains(record.id),
        ),
    ];
  }

  /// The ids of the [records] whose downloaded file is still there.
  static Future<Set<String>> _withFiles(
    List<PodcastEpisodeRecord> records,
  ) async {
    final paths = await Future.wait(records.map(_downloaded));
    return {
      for (final (index, record) in records.indexed)
        if (paths[index] != null) record.id,
    };
  }

  /// The downloaded file of [record] when it is still there.
  static Future<String?> _downloaded(PodcastEpisodeRecord record) async {
    final path = record.downloadedPath;
    if (path == null || path.isEmpty) return null;
    return await fileExists(path) ? path : null;
  }

  Future<List<PlayableMedia>> _episodePlayables(
    List<PodcastEpisodeRecord> records,
    PodcastShow show,
  ) async {
    final paths = await Future.wait(records.map(_downloaded));
    return [
      for (var i = 0; i < records.length; i++)
        episodePlayable(records[i].episode, show, downloadedPath: paths[i]),
    ];
  }

  /// A show's episodes from the chosen one on in the order listed, or a
  /// Continue or New episode alone, as Home plays it. Each resumes where it
  /// stopped.
  Future<BrowserQueue?> _episodeQueue(Map<String, String> query) async {
    final id = query['id'] ?? '';
    final showId = query['show'];
    final found = showId == null ? await _single(id) : await _episodes(showId);
    if (found == null) return null;
    final (show, records) = found;
    final index = records.indexWhere((record) => record.id == id);
    if (index < 0) return null;
    _noteEpisode(records[index].episode);
    return (
      items: await _episodePlayables(records, show),
      index: index,
      shuffle: false,
    );
  }

  Future<(PodcastShow, List<PodcastEpisodeRecord>)?> _single(String id) async {
    final record = await podcasts.episode(id);
    if (record == null) return null;
    final show = await podcasts.show(record.episode.showId);
    return show == null ? null : (show, [record]);
  }

  void _noteEpisode(PodcastEpisode episode) {
    final note = _browser.onEpisode ?? _clearNew;
    unawaited(
      note(episode).catchError((Object error) {
        // The episode only keeps its New mark.
      }),
    );
  }

  Future<void> _clearNew(PodcastEpisode episode) async {
    await podcasts.clearNew(episode.id);
  }

  // Audiobooks.

  Future<List<(Audiobook, AudiobookProgress)>> _books() async {
    final books = await audiobooks.books();
    final stored = await progress.forCollections([
      for (final book in books) book.id,
    ]);
    return [
      for (final book in books..sort(_byTitle))
        (book, AudiobookProgress.of(book, stored[book.id] ?? const {})),
    ];
  }

  static int _byTitle(Audiobook a, Audiobook b) {
    final order = AudiobookNames.natural(a.title, b.title);
    return order != 0 ? order : a.id.compareTo(b.id);
  }

  MediaItem _bookItem(
    Audiobook book,
    AudiobookProgress heard,
    String list, {
    String? subtitle,
    String? group,
  }) => MediaItem(
    id: MediaLibraryBrowser._id('book', {'list': list, 'id': book.id}),
    title: book.title,
    artist: subtitle ?? (book.author.isEmpty ? null : book.author),
    duration: heard.total > Duration.zero ? heard.total : null,
    artUri: _browser._browserArt(book.coverPath),
    extras: {
      ...?MediaLibraryBrowser._group(group),
      _statusKey: heard.finished ? 2 : (heard.started ? 1 : 0),
      if (heard.inProgress) _percentKey: heard.fraction,
    },
  );

  Future<List<MediaItem>> bookItems() async {
    if (!_shown) return const [];
    final books = await _books();
    return [
      for (final (book, heard) in _started(books).take(_continueLimit))
        _bookItem(book, heard, 'continue', group: _l10n.audiobookContinueShelf),
      for (final (book, heard) in books)
        _bookItem(book, heard, 'all', group: _l10n.audiobookAllBooks),
    ];
  }

  /// The [books] started and not finished, the latest heard first.
  static List<(Audiobook, AudiobookProgress)> _started(
    List<(Audiobook, AudiobookProgress)> books,
  ) => [
    for (final entry in books)
      if (entry.$2.inProgress) entry,
  ]..sort((a, b) => _heardAt(b.$2).compareTo(_heardAt(a.$2)));

  static DateTime _heardAt(AudiobookProgress heard) =>
      heard.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  /// Every part of a book, from where listening stopped, as the book page
  /// plays it.
  Future<BrowserQueue?> _bookQueue(String id) async {
    final book = await audiobooks.book(id);
    if (book == null) return null;
    final items = bookPlayables(book);
    if (items.isEmpty) return null;
    final heard = AudiobookProgress.of(
      book,
      await progress.forCollection(book.id),
    );
    final index = heard.inProgress ? heard.currentPart : 0;
    return (
      items: items,
      index: index.clamp(0, items.length - 1),
      shuffle: false,
    );
  }

  // Playing and searching.

  Future<BrowserQueue?> queueFor(Uri uri) async {
    if (!_shown) return null;
    return switch (uri.path) {
      'station' => _stationQueue(uri.queryParameters),
      'episode' => _episodeQueue(uri.queryParameters),
      'book' => _bookQueue(uri.queryParameters['id'] ?? ''),
      _ => null,
    };
  }

  Future<List<RadioStation>> _matchingStations(
    LibrarySearchQuery search,
  ) async {
    final (favorites, recents) = await _stations();
    return [
      for (final station in [...favorites, ...recents])
        if (search.matches(station.name)) station,
    ];
  }

  Future<List<PodcastShow>> _matchingShows(LibrarySearchQuery search) async => [
    for (final show in await podcasts.shows())
      if (search.matches(show.title) || search.matches(show.author)) show,
  ];

  Future<List<(Audiobook, AudiobookProgress)>> _matchingBooks(
    LibrarySearchQuery search,
  ) async => [
    for (final entry in await _books())
      if (search.matches(entry.$1.title) || search.matches(entry.$1.author))
        entry,
  ];

  Future<List<MediaItem>> search(String text) async {
    if (!_shown) return const [];
    final search = LibrarySearchQuery(text);
    final (stations, shows, books) = await (
      _matchingStations(search),
      _matchingShows(search),
      _matchingBooks(search),
    ).wait;
    final saved = {for (final station in await radio.favorites()) station.id};
    return [
      for (final station in stations)
        _stationItem(
          station,
          saved.contains(station.id) ? 'favorites' : 'recent',
          group: _l10n.navRadio,
        ),
      for (final show in shows) _showItem(show, group: _l10n.podcastTitle),
      for (final (book, heard) in books)
        _bookItem(book, heard, 'all', group: _l10n.audiobookTitle),
    ];
  }

  /// What a spoken request plays when no song, album, artist or playlist
  /// matches: a station, then a book, then a show's newest episode.
  Future<BrowserQueue?> queueForSearch(String text) async {
    if (!_shown) return null;
    final search = LibrarySearchQuery(text);
    final stations = await _matchingStations(search);
    if (stations.isNotEmpty) {
      final saved = {for (final station in await radio.favorites()) station.id};
      final first = stations.first;
      return _stationQueue({
        'list': saved.contains(first.id) ? 'favorites' : 'recent',
        'id': first.id,
      });
    }
    final books = await _matchingBooks(search);
    if (books.isNotEmpty) return _bookQueue(books.first.$1.id);
    final shows = await _matchingShows(search);
    if (shows.isEmpty) return null;
    final found = await _episodes(shows.first.id);
    if (found == null || found.$2.isEmpty) return null;
    return _episodeQueue({'show': shows.first.id, 'id': found.$2.first.id});
  }
}
