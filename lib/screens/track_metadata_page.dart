part of 'track_metadata_screen.dart';

/// A song's page with the large cover of the collection pages: its sound, its
/// words, what it is and its file. The song itself, its file work and its
/// menu live in [_TrackMetadataScreenState]; a new widget comes with each of
/// its builds.
class _SongPage extends ConsumerStatefulWidget {
  const _SongPage({required this.song});

  final _TrackMetadataScreenState song;

  @override
  ConsumerState<_SongPage> createState() => _SongPageState();
}

/// What the sheet with all the words shows of the page under it.
typedef _WordsView = ({
  SongLyrics lyrics,
  String? source,
  WordsTools tools,
  ValueChanged<LyricLine>? onLine,
});

/// How the page's sections stand: the width of the facts in a wide page, and
/// how many tiles go beside each other.
typedef _SongLayout = ({
  CollectionForm form,
  bool twoColumns,
  double? facts,
  int tiles,
});

class _SongPageState extends ConsumerState<_SongPage>
    with TickerProviderStateMixin {
  // An upright 800 dp tablet is 667 wide here, under AdaptiveUiScaler.
  static const _twoColumnsFrom = 640.0;

  /// The room beside the cover from which the lyrics stand next to the facts,
  /// and what the facts keep of it. Tablets are drawn larger, a computer not.
  static double get _wordsFrom => isDesktopPlatform ? 680.0 : 620.0;
  static double get _factsFrom => isDesktopPlatform ? 424.0 : 320.0;
  static const _factsGap = 26.0;
  static const _margin = 16.0;

  late final _pull = SongPull(vsync: this, turn: _turn);
  final _check = SongSoundCheck();
  final _sheet = ValueNotifier<_WordsView?>(null);

  SongLyrics? _lyrics;
  String? _readFrom;

  /// Whether an online search for the words runs, for which song.
  String? _lookingFor;

  /// The title that shows, and whether it came without its explicit badge.
  String? _titled;
  bool _badgeGrows = false;

  /// The song whose details are being looked up, and the one they came for.
  String? _finding;
  String? _found;

  _TrackMetadataScreenState get _song => widget.song;
  int get _place => _song._navigationIndex ?? 0;
  bool get _gone =>
      _song._fileAccess is FileAccessMissing && !_song._isNetworkItem;
  bool get _looking => _lookingFor == _song._itemId;

  @override
  void initState() {
    super.initState();
    _read();
    // The neighbours' covers wait for the page's way in.
    unawaited(
      _song._entered.future.then((_) {
        if (!mounted) return;
        _read();
        _refresh();
      }),
    );
  }

  @override
  void didUpdateWidget(_SongPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _read();
  }

  @override
  void dispose() {
    _pull.dispose();
    _check.dispose();
    _sheet.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Takes over what the song's state found since the last build.
  void _read() {
    final song = _song;
    final words = song._rawLyrics ?? song._lyrics;
    if (words != _readFrom) {
      _readFrom = words;
      _lyrics = words == null
          ? null
          : SongLyrics.parse(song._rawLyrics, song._lyrics);
    }
    if (song.trackName != _titled) {
      _titled = song.trackName;
      _badgeGrows = !song.isExplicit;
    }
    final path = song.rawFilePath;
    // Taken to be there until it was looked for, as its buttons are.
    _check.open(
      song._fileExists || song._fileAccess == null ? path : null,
      codecHint: song._storedAudioFormat,
      authentic: HiResCheckCard.isCandidate(path, song._storedAudioFormat),
      ready: song._fileExists && song._entered.isCompleted,
    );
  }

  bool _turn(int step, {required bool ask}) {
    if (ask) return _song._neighborIndex(step) != null;
    if (!_song._turnTo(step)) return false;
    unawaited(_song._checkFile());
    return true;
  }

  void _step(int step) =>
      _pull.go(step, still: MediaQuery.disableAnimationsOf(context));

  _SongLayout _layoutOf(BuildContext context) {
    final form = collectionFormOf(context) ?? CollectionForm.over;
    final width = MediaQuery.sizeOf(context).width;
    // Large type needs the whole line for a fact.
    final large = MediaQuery.textScalerOf(context).scale(16) > 25;
    if (form != CollectionForm.pane) {
      return (
        form: form,
        twoColumns: form == CollectionForm.side && width >= _twoColumnsFrom,
        facts: null,
        tiles: large ? 1 : 2,
      );
    }
    final columns = CollectionColumns.of(context);
    final room = width - columns.songs - columns.end;
    if (room < _wordsFrom) {
      return (
        form: form,
        twoColumns: false,
        facts: null,
        tiles: large
            ? 1
            : room >= 520
            ? 3
            : 2,
      );
    }
    return (
      form: form,
      twoColumns: true,
      facts: math.min(
        560,
        _factsFrom + 0.35 * math.max(0, room - (isDesktopPlatform ? 780 : 620)),
      ),
      tiles: large ? 1 : 2,
    );
  }

  @override
  Widget build(BuildContext context) {
    final song = _song;
    final source = song._artworkSource;
    final still = MediaQuery.disableAnimationsOf(context);
    final playback = ref.watch(
      mediaItemPlaybackUiProvider((id: song._itemId, path: song.rawFilePath)),
    );
    final showsPlayer = ref.watch(playerUiEnabledProvider);
    final again = _gone ? _watchDownload() : null;
    final layout = _layoutOf(context);
    final plays = playback.isCurrent && playback.isPlaying;

    Widget page = CollectionTint(
      source: source == null || isHttpCoverUrl(source)
          ? source
          : coverFilePath(source),
      child: SungLineFollower(
        lyrics: _lyrics,
        plays: plays,
        builder: (context, sung) => Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              CustomScrollView(
                controller: song.scrollController,
                slivers: [
                  _header(context, layout, playback, again, showsPlayer),
                  CollectionSliver(
                    listMargin: _margin,
                    sliver: SliverToBoxAdapter(
                      // Only the cover flies: skip the walk through the facts.
                      child: HeroMode(
                        enabled: false,
                        child: _sections(
                          context,
                          layout,
                          sung,
                          plays: plays,
                          again: again,
                          showsPlayer: showsPlayer,
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: isDesktopPlatform ? desktopDetailBottomInset : 32,
                    ),
                  ),
                  const NavBarSliverSpacer(),
                ],
              ),
              if (layout.facts case final facts?)
                _wordsColumn(context, facts, sung, showsPlayer),
            ],
          ),
        ),
      ),
    );
    if (song._hasTrackSwipeNavigation) {
      page = SongPullArea(pull: _pull, child: page);
      if (isDesktopPlatform) {
        page = CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                _step(-1),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                _step(1),
          },
          child: Focus(autofocus: true, skipTraversal: true, child: page),
        );
      }
    }
    return SongTurn(
      step: still ? 0 : song._metadataTransitionDirection,
      child: page,
    );
  }

  // The cover, the names and the bar.

  Widget _header(
    BuildContext context,
    _SongLayout layout,
    MediaPlaybackUi playback,
    DownloadItem? again,
    bool showsPlayer,
  ) {
    final song = _song;
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final album = song.albumName.trim();
    final hasFile = song._fileExists || song._fileAccess == null;
    return CollectionHero(
      kind: HeroPictureKind.cover,
      title: song.trackName,
      titleEnd: song.isExplicit ? 30 : 0,
      titleBuilder: (context, style, lines) => PulledWords(
        pull: _pull,
        child: StepSwap(
          value: song.trackName,
          step: SongTurn.of(context),
          child: Text.rich(
            TextSpan(
              text: song.trackName,
              children: [
                if (song.isExplicit)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: _TitleBadge(
                      grows: _badgeGrows,
                      child: ExplicitBadge(colorScheme: scheme),
                    ),
                  ),
              ],
            ),
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ),
      subtitle: PulledWords(
        pull: _pull,
        child: _HeaderLink(
          song.artistName,
          style: SongTextStyles.value(
            context,
          ).copyWith(fontSize: 17, height: 25 / 17),
          onTap: () => navigateToArtistCredits(
            this.context,
            artistNames: song.artistName,
          ),
        ),
      ),
      meta: album.isEmpty
          ? null
          : PulledWords(
              pull: _pull,
              child: _HeaderLink(
                album,
                style: SongTextStyles.label(context).copyWith(
                  fontSize: 15,
                  height: 22 / 15,
                  fontWeight: FontWeight.w500,
                ),
                onTap: _openAlbum,
              ),
            ),
      picture: (context, side) => _cover(context, side, layout.form),
      actions: Builder(
        builder: (context) => HeroScope.placeOf(context) == HeroPlace.corner
            ? _mainButton(context, playback, again)
            : HeroActionRow(
                children: [
                  if (hasFile && showsPlayer)
                    HeroRowButton(
                      icon: Icons.playlist_add,
                      label: l10n.trackAddToQueue,
                      onPressed: () => song._enqueueThis(ref, playNext: false),
                    ),
                  if (song._fileAccess == null
                      ? !song._isNetworkItem
                      : song._canEditMetadataFile)
                    HeroRowButton(
                      icon: Icons.edit_outlined,
                      label: l10n.trackEditMetadata,
                      onPressed: () => song._showEditMetadataSheet(
                        this.context,
                        song.ref,
                        Theme.of(this.context).colorScheme,
                      ),
                    ),
                ],
              ),
      ),
      leading: AppIconButton(
        icon: const AppIcon(Icons.arrow_back),
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: song._popWithMetadataResult,
      ),
      barLeading: song._hasTrackSwipeNavigation && song._navigationLength > 1
          ? SongPlaceGroup(
              index: _place,
              length: song._navigationLength,
              onStep: _step,
            )
          : null,
      barActions: [
        Builder(
          builder: (button) => AppIconButton(
            icon: const AppIcon(Icons.more_vert),
            tooltip: MaterialLocalizations.of(context).showMenuTooltip,
            onPressed: () => song._showOptionsMenu(
              this.context,
              song.ref,
              Theme.of(this.context).colorScheme,
              anchor: mornyeMenuAnchor(button),
            ),
          ),
        ),
      ],
    );
  }

  Widget _mainButton(
    BuildContext context,
    MediaPlaybackUi playback,
    DownloadItem? again,
  ) {
    final song = _song;
    final l10n = context.l10n;
    final fetches = _gone && song._canSaveSidecarFiles;
    final plays = playback.isCurrent && playback.isPlaying;
    final (icon, label) = fetches
        ? (Icons.download_rounded, l10n.trackRedownload)
        : plays
        ? (Icons.pause_rounded, l10n.actionPause)
        : (Icons.play_arrow_rounded, l10n.trackMetadataPlay);
    return HeroMainButton(
      icon: icon,
      label: label,
      playing: plays,
      progress: again == null
          ? null
          : again.status == DownloadStatus.finalizing
          ? 1
          : again.progress,
      rollWith: _pull.offset,
      roll: () => _pull.roll,
      onPressed: again != null
          ? null
          : fetches
          ? () => redownloadTrack(
              this.context,
              ref,
              song._redownloadSource,
              sourceTrackId: song._spotifyId,
            )
          : playback.isCurrent
          ? () => ref
                .read(musicPlayerControllerProvider)
                .togglePlayPause(playback.isPlaying)
          : song._fileExists || song._fileAccess == null
          ? () => song._openFile(this.context, song.rawFilePath)
          : null,
    );
  }

  void _openAlbum() => navigateToAlbum(
    context,
    albumName: _song.albumName,
    artistName: _song.albumArtist ?? _song.artistName,
    coverUrl: _song._coverUrl,
  );

  Widget _cover(BuildContext context, double side, CollectionForm form) {
    final song = _song;
    final source = song._artworkSource;
    final length = math.max(1, song._navigationLength);
    return CoverViewerTap(
      cover: source,
      songFile: song._fileExists ? song.cleanFilePath : null,
      title: song.trackName,
      artist: song.artistName,
      enabled: source != null,
      child: Hero(
        tag: song._coverHeroTag,
        transitionOnUserGestures: heroFollowsBackSwipe(context),
        flightShuttleBuilder: (flight, animation, direction, from, to) =>
            _CoverOnItsWay(
              along: animation,
              child: song._coverFlight(
                flight,
                animation,
                direction,
                from,
                to,
                side,
                source != null,
                landing: form == CollectionForm.over
                    ? const BorderRadius.vertical(
                        bottom: Radius.circular(HeroMetrics.corner),
                      )
                    : BorderRadius.circular(HeroMetrics.corner),
              ),
            ),
        child: SizedBox.square(
          dimension: side,
          child: SongCovers(
            pull: _pull,
            index: _place,
            length: length,
            side: side,
            beside: song._entered.isCompleted,
            coverAt: (context, index) => index == _place
                ? _SongCover(
                    source: source,
                    landed: () => song._landedCover,
                    gone: _gone,
                  )
                : _SongCover(source: _sourceAt(index)),
          ),
        ),
      ),
    );
  }

  /// The cover of a song beside this one, as it shows once it is turned to.
  String? _sourceAt(int index) {
    final screen = _song.widget;
    final download =
        _song._downloadedAgain[index] ??
        screen.historyNavigationItems?.elementAtOrNull(index);
    final local = screen.localNavigationItems?.elementAtOrNull(index);
    return resolveMetadataArtworkSource(
      embeddedCoverPath: DownloadedEmbeddedCoverResolver.resolve(
        download?.filePath ?? local?.filePath,
        onChanged: _refresh,
      ),
      localCoverPath: download == null ? local?.coverPath : null,
      remoteCoverUrl: download == null
          ? null
          : metadataRemoteCoverUrl(download.coverUrl),
    );
  }

  // The sections.

  Widget _sections(
    BuildContext context,
    _SongLayout layout,
    ValueListenable<SungLine?> sung, {
    required bool plays,
    required DownloadItem? again,
    required bool showsPlayer,
  }) {
    final actions = _actions();
    final facts = _song._metadataFacts(context);
    final warning = _warning(context, again);
    final sound = SongSoundSection(
      check: _check,
      facts: _soundFacts(context),
      actions: actions,
      playing: plays,
      gone: _gone,
      columns: layout.tiles,
    );
    final about = _about(context, layout, actions, facts, plays);
    final file = _file(context, layout, actions, facts);
    final words = SongWordsSection(
      lyrics: _lyrics,
      sung: sung,
      notice: _notice(context),
      source: _lyricsFrom(context),
      tools: _wordsTools(),
      // A computer's window has a pointer to scroll the open card with.
      onOpen: isDesktopPlatform ? null : (from) => _openWords(from, sung),
    );
    _tellSheet(showsPlayer);

    Widget column(List<Widget> sections) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, section) in sections.indexed) ...[
          if (index > 0) SizedBox(height: isDesktopPlatform ? 18 : 24),
          section,
        ],
      ],
    );
    final Widget body;
    if (layout.facts case final width?) {
      body = Align(
        alignment: AlignmentDirectional.topStart,
        child: SizedBox(
          width: width,
          child: column([?warning, sound, about, file]),
        ),
      );
    } else if (layout.twoColumns) {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 24,
        children: [
          Expanded(child: column([?warning, sound, file])),
          Expanded(child: column([words, about])),
        ],
      );
    } else {
      body = column([?warning, sound, words, about, file]);
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        _margin,
        layout.form == CollectionForm.pane ? 0 : 14,
        _margin,
        0,
      ),
      child: body,
    );
  }

  Widget _section(
    String title,
    List<FactCell> cells,
    _SongLayout layout, {
    List<Widget>? tools,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SongSectionHeading(title, tools: tools),
      FactRun(cells: cells, columns: layout.tiles),
    ],
  );

  FactActions _actions() => FactActions(
    copy: (value) => unawaited(Clipboard.setData(ClipboardData(text: value))),
    menu: (label, value, position) {
      final item = _MetadataItem(label, value);
      final all = _song._metadataFacts(context).all;
      if (position == null) {
        unawaited(
          _song._showMetadataCopySheet(
            context,
            metadata: item,
            allMetadata: all,
          ),
        );
      } else {
        _song._showMetadataCopyMenu(
          context,
          position,
          metadata: item,
          allMetadata: all,
        );
      }
    },
  );

  /// Says why the song cannot play while its file is out of reach.
  Widget? _warning(BuildContext context, DownloadItem? again) {
    final message = _song._fileAccessMessage(context);
    if (message == null) return null;
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final comesBack = _gone && _song._canSaveSidecarFiles;
    final (title, hint) = errorSentences(message);
    return FactRun(
      cells: [
        FactCell(
          'gone',
          FactTile(
            value: !_gone
                ? title
                : again != null
                ? l10n.songDownloadingAgain
                : l10n.songFileGone,
            label: !_gone
                ? hint ?? ''
                : again != null
                ? l10n.songDownloadingAgainHint
                : l10n.songFileGoneHint,
            details: (_gone ? comesBack : hint != null)
                ? null
                : const SizedBox.shrink(),
            leading: AppIcon(Icons.link_off_rounded, color: scheme.error),
            // At full strength the dark theme's container outshines the cover.
            color: scheme.brightness == Brightness.dark
                ? Color.alphaBlend(
                    scheme.errorContainer.withValues(alpha: 0.45),
                    scheme.surfaceContainer,
                  )
                : scheme.errorContainer,
            ink: scheme.onErrorContainer,
          ),
          wide: true,
        ),
      ],
      columns: 1,
    );
  }

  SongSoundFacts _soundFacts(BuildContext context) {
    final song = _song;
    final l10n = context.l10n;
    final name = song._extractFileNameFromPathOrUri(song.rawFilePath);
    final known =
        normalizeOptionalString(song._storedAudioFormat) != null ||
        name.contains('.');
    final format = song._displayFormatLabelForFile(name);
    final lossy = isLossyAudioFormat(normalizeAudioFormatValue(format));
    final depth = song.bitDepth ?? 0;
    final rate = song.sampleRate ?? 0;
    final bitrate = song._audioBitrate ?? 0;
    final length = song.duration;
    final frequency = rate > 0 ? SongVerdict.frequency(rate.toDouble()) : null;
    final bits = !lossy && depth > 0 ? '$depth-bit' : null;
    final speed = bitrate > 0
        ? '${NumberFormat.decimalPattern(Localizations.localeOf(context).toLanguageTag()).format(bitrate)} kbps'
        : null;
    final title = bits != null
        ? [bits, ?frequency].join(', ')
        : lossy && speed != null
        ? speed
        : song._displayAudioQuality ?? format;
    String? tag(String key) =>
        normalizeOptionalString(song._editedMetadata?[key]?.toString());
    List<(String, String)> tags(List<(String, String)> keys) => [
      for (final (label, key) in keys)
        if (tag(key) case final value?) (label, value),
    ];
    return SongSoundFacts(
      title: title,
      details: [
        if (known && title != format) format,
        if (bits != null) ?speed else if (title == speed) ?frequency,
        if (length != null) formatClock(length),
      ].join(', '),
      format: format,
      length: length == null ? null : formatClock(length),
      kiloHertz: rate > 0 ? rate / 1000 : 44.1,
      bitDepth: depth > 0 ? depth : null,
      lossy: lossy,
      path: song.rawFilePath,
      codecHint: song._storedAudioFormat,
      exportName: song._buildSaveBaseName(),
      songName: '${song.artistName} - ${song.trackName}',
      gains: tags([
        (l10n.trackReplayGainTrackGain, 'replaygain_track_gain'),
        (l10n.trackReplayGainAlbumGain, 'replaygain_album_gain'),
      ]),
      peaks: tags([
        (l10n.trackReplayGainTrackPeak, 'replaygain_track_peak'),
        (l10n.trackReplayGainAlbumPeak, 'replaygain_album_peak'),
      ]),
    );
  }

  Widget _about(
    BuildContext context,
    _SongLayout layout,
    FactActions actions,
    _MetadataFacts facts,
    bool plays,
  ) {
    final song = _song;
    final l10n = context.l10n;
    final album = song.albumName.trim();
    final number = song.trackNumber ?? 0;
    final total = song.totalTracks ?? 0;
    final disc = song.discNumber ?? 0;
    final discs = song.totalDiscs ?? 0;
    final artist = song.albumArtist?.trim() ?? '';
    final date = song.releaseDate?.trim() ?? '';
    final kind = song.albumType;
    final mood = normalizeOptionalString(
      song._editedMetadata?['mood']?.toString(),
    );
    final tempo = readPositiveInt(song._editedMetadata?['bpm']);
    FactCell? fact(String id, String label, String? value) {
      final text = value?.trim() ?? '';
      return text.isEmpty ? null : actions.cell(id, label, text);
    }

    return _section(
      l10n.songAbout,
      [
        if (album.isNotEmpty)
          FactCell(
            'album',
            FactTile(
              value: album,
              label: number > 0 && total >= number
                  ? l10n.songPlaceOfTotal(number, total)
                  : number > 0
                  ? l10n.songPlace(number)
                  : l10n.trackAlbum,
              trailing: TrackDial.shows(number, total)
                  ? TrackDial(number: number, total: total)
                  : null,
              onTap: _openAlbum,
              onMenu: (position) =>
                  actions.menu(l10n.trackAlbum, album, position),
            ),
            wide: true,
          ),
        if (artist != song.artistName.trim())
          ?fact('album-artist', l10n.trackAlbumArtist, artist),
        // The only disc of an album goes without saying.
        if (disc > 1 || disc > 0 && discs > 1)
          actions.cell(
            'disc',
            l10n.trackDiscNumber,
            discs >= disc ? l10n.songNumberOfTotal('$disc', '$discs') : '$disc',
          ),
        if (date.isNotEmpty)
          actions.cell(
            'released',
            l10n.trackReleaseDate,
            formatLongReleaseDate(context, date),
            copied: date,
          ),
        if (kind != null)
          ?fact(
            'kind',
            l10n.trackAlbumType,
            kind[0].toUpperCase() + kind.substring(1),
          ),
        ?fact('genre', l10n.trackGenre, song.genre),
        ?fact('mood', l10n.trackMood, mood),
        if (tempo != null)
          actions.cell(
            'tempo',
            l10n.songTempo,
            '$tempo ${l10n.trackBpm}',
            copied: '$tempo',
            trailing: TempoDot(bpm: tempo, beats: plays),
          ),
        ?fact('composer', l10n.editMetadataFieldComposer, song.composer),
        ?fact('label', l10n.trackLabel, song.label),
        ?fact('copyright', l10n.trackCopyright, song.copyright),
        if (song.comment case final comment?)
          actions.cell(
            'comment',
            l10n.editMetadataFieldComment,
            comment,
            wide: true,
          ),
        ?_missing(context),
      ],
      layout,
      tools: [
        SongRoundTool(
          icon: Icons.copy_all_rounded,
          label: l10n.metadataCopyAll,
          onPressed: () => song._copyToClipboard(
            this.context,
            facts.all
                .map((item) => '${item.label}: ${item.rawValue}')
                .join('\n'),
          ),
        ),
      ],
    );
  }

  List<String> _missingDetails(AppLocalizations l10n) {
    final song = _song;
    bool lacks(String? value) => value == null || value.trim().isEmpty;
    return [
      if (lacks(song.releaseDate)) l10n.trackReleaseDate,
      if (lacks(song.genre)) l10n.trackGenre,
      if (lacks(song.label)) l10n.trackLabel,
    ];
  }

  /// Offers to look up what the file does not say. One gap is common, so it
  /// takes two.
  FactCell? _missing(BuildContext context) {
    final song = _song;
    final l10n = context.l10n;
    final id = song._itemId;
    final undo = _found == id && song._reEnrichUndoAvailable;
    final missing = _missingDetails(l10n);
    if (!undo &&
        (!song._fileExists ||
            song._isNetworkItem ||
            song._editedMetadata == null ||
            missing.length < 2)) {
      return null;
    }
    final finding = _finding == id;
    return FactCell(
      'missing',
      FactTile(
        value: undo
            ? l10n.songDetailsAdded
            : l10n.songMissing(missing.join(', ')),
        label: '',
        details: const SizedBox.shrink(),
        color: Theme.of(context).colorScheme.secondaryContainer,
        ink: Theme.of(context).colorScheme.onSecondaryContainer,
        trailing: SongPill(
          label: undo
              ? l10n.trackReEnrichUndoAction
              : finding
              ? l10n.songLooking
              : l10n.songFindDetails,
          quiet: undo,
          onPressed: undo
              ? _undoDetails
              : finding
              ? null
              : _findDetails,
        ),
      ),
      wide: true,
    );
  }

  Future<void> _findDetails() async {
    final id = _song._itemId;
    final l10n = context.l10n;
    final before = _missingDetails(l10n).length;
    setState(() => _finding = id);
    await _song._reEnrichMetadata();
    if (!mounted) return;
    setState(() {
      _finding = null;
      if (_song._itemId == id && _missingDetails(l10n).length < before) {
        _found = id;
      }
    });
  }

  Future<void> _undoDetails() async {
    await _song._undoReEnrich(confirm: false);
    if (mounted) setState(() => _found = null);
  }

  Widget _file(
    BuildContext context,
    _SongLayout layout,
    FactActions actions,
    _MetadataFacts facts,
  ) {
    final song = _song;
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final (:name, :folders) = _pathParts(l10n);
    final path = song.cleanFilePath;
    final service = song._service;
    final upc = song.upc;
    final barcode = upc == null ? null : encodeRetailBarcode(upc);
    const plateInk = Color(0xff17171c);
    return _section(
      l10n.songFile,
      [
        FactCell(
          'path',
          FactTile(
            label: l10n.audioInfoLocation,
            value: name,
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: FactTile.hoverFill(context),
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: AppIcon(
                Icons.folder_rounded,
                size: 22,
                color: scheme.primary,
              ),
            ),
            details: _PathCrumbs(folders),
            onCopy: () => song._copyToClipboard(this.context, path),
            onMenu: (position) =>
                actions.menu(l10n.audioInfoLocation, path, position),
          ),
          wide: true,
        ),
        if (song._fileSize case final size?)
          actions.cell('size', l10n.audioInfoFileSize, formatBytes(size)),
        actions.cell(
          'added',
          song._isLocalItem ? l10n.trackAddedToLibrary : l10n.trackDownloaded,
          song._formatFullDate(context, song._addedAt),
        ),
        if (song._embeddedCoverDimensions case final cover?)
          actions.cell(
            'cover',
            l10n.trackCoverResolution,
            '${cover.width} × ${cover.height} px',
          ),
        if (!song._isLocalItem && service.isNotEmpty)
          actions.cell(
            'from',
            l10n.songDownloadedFrom,
            service[0].toUpperCase() + service.substring(1),
          ),
        // The ISRC and the ID the song has at its service.
        for (final item in facts.release)
          if (item.copyable)
            actions.cell(
              item.label,
              item.label,
              item.value,
              copied: item.rawValue,
            ),
        if (song._hasServiceLink)
          FactCell(
            'open',
            FactTile(
              label: l10n.songPageOnline,
              value: song._openServiceLabel(l10n),
              trailing: AppIcon(
                Icons.open_in_new_rounded,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              onTap: () => song._openServiceUrl(this.context),
            ),
            wide: true,
          ),
        if (barcode != null)
          FactCell(
            'barcode',
            FactTile(
              label: l10n.editMetadataFieldUpc,
              above: RetailBarcodeBars(barcode, height: 58),
              color: const Color(0xfffdfcff),
              ink: plateInk,
              details: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Text(
                      l10n.editMetadataFieldUpc,
                      style: SongTextStyles.label(
                        context,
                      ).copyWith(color: plateInk.withValues(alpha: 0.75)),
                    ),
                  ),
                  Text(
                    barcode.value,
                    style: SongTextStyles.label(context).copyWith(
                      color: plateInk,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.6,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              onCopy: () => song._copyToClipboard(this.context, barcode.value),
              onMenu: (position) =>
                  actions.menu(l10n.editMetadataFieldUpc, upc!, position),
            ),
            wide: true,
          )
        else if (upc != null)
          actions.cell('barcode', l10n.editMetadataFieldUpc, upc),
      ],
      layout,
      tools: [
        if (song._fileExists && canRevealInFileManager(path))
          SongRoundTool(
            icon: Icons.folder_open_rounded,
            label: revealInFileManagerLabel(l10n),
            onPressed: () => revealWithFeedback(this.context, path),
          ),
      ],
    );
  }

  /// The file's name and the folders it lies in, as people know them.
  ({String name, List<String> folders}) _pathParts(AppLocalizations l10n) {
    final song = _song;
    var shown = song._formatPathForDisplay(song.rawFilePath);
    if (song._isNetworkItem) {
      // A server's own ID says nothing to a person.
      shown = shown.replaceFirst(RegExp('^network://[^/]*/'), '');
    }
    final parts = shown
        .split(RegExp(r'[\\/]+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.length < 2 || shown.startsWith('content://')) {
      return (
        name: song._extractFileNameFromPathOrUri(song.rawFilePath),
        folders: const [],
      );
    }
    final name = parts.removeLast();
    const phone = ['storage', 'emulated', '0'];
    if (parts.length > phone.length &&
        listEquals(parts.sublist(0, phone.length), phone)) {
      parts.removeRange(0, phone.length);
    }
    const most = 5;
    return (
      name: name,
      folders: parts.length > most
          ? ['…', ...parts.skip(parts.length - most + 1)]
          : parts,
    );
  }

  // The words.

  /// Where the words are from, in plain words for the file itself.
  String? _lyricsFrom(BuildContext context) {
    final l10n = context.l10n;
    final source = _song._lyricsSource;
    return source == 'Embedded' || source == l10n.trackLyricsEmbeddedSource
        ? l10n.songLyricsInFile
        : source;
  }

  WordsNotice? _notice(BuildContext context) {
    final song = _song;
    final l10n = context.l10n;
    if (_lyrics != null) return null;
    if (song._isInstrumental) {
      return WordsNotice(l10n.trackInstrumental, hint: l10n.songNoWords);
    }
    final action = _looking ? l10n.songLooking : l10n.songLyricsLook;
    final onAction = _looking ? null : _look;
    if (song._lyricsError case final error?) {
      return WordsNotice(error, action: l10n.dialogRetry, onAction: _look);
    }
    if (song._fileAccess != null && !song._fileExists) {
      return WordsNotice(
        l10n.songLyricsGone,
        hint: l10n.songLyricsGoneHint,
        action: action,
        onAction: onAction,
      );
    }
    if (!song._embeddedLyricsChecked && !_looking) return null;
    return WordsNotice(
      l10n.trackLyricsNotInFile,
      hint: l10n.songLyricsLookHint,
      action: action,
      onAction: onAction,
    );
  }

  WordsTools _wordsTools() {
    final song = _song;
    return WordsTools(
      onCopy: () => song._copyToClipboard(context, song._lyrics ?? ''),
      onSave: !song._lyricsEmbedded && song._canEditMetadataFile
          ? song._embedLyrics
          : null,
      saved: song._lyricsEmbedded,
      onLook: _looking ? null : _look,
      looking: _looking,
    );
  }

  Future<void> _look() async {
    final id = _song._itemId;
    if (_lookingFor == id) return;
    setState(() => _lookingFor = id);
    await _song._lookForLyrics();
    if (mounted && _lookingFor == id) setState(() => _lookingFor = null);
  }

  /// Plays the song from [line] on.
  Future<void> _playFrom(LyricLine line) async {
    final song = _song;
    final path = song.rawFilePath;
    final row = (id: song._itemId, path: path);
    final before = ref.read(mediaItemPlaybackUiProvider(row));
    if (!before.isCurrent) await song._openFile(context, path);
    if (!mounted) return;
    final now = songLyricsOffsetKeyOf(ref.read(currentMediaItemProvider).value);
    final offset = ref.read(lyricsOffsetMsForSongProvider(now));
    final at = line.time + Duration(milliseconds: offset);
    final player = ref.read(musicPlayerControllerProvider);
    await player.seek(at < Duration.zero ? Duration.zero : at);
    if (before.isCurrent && !before.isPlaying) {
      await player.togglePlayPause(false);
    }
  }

  ValueChanged<LyricLine>? _onLine(bool showsPlayer) =>
      showsPlayer && (_song._fileExists || _song._fileAccess == null)
      ? _playFrom
      : null;

  Widget _wordsColumn(
    BuildContext context,
    double facts,
    ValueListenable<SungLine?> sung,
    bool showsPlayer,
  ) {
    final columns = CollectionColumns.of(context);
    return PositionedDirectional(
      start: columns.songs + facts + _factsGap,
      end: columns.end,
      top:
          MediaQuery.paddingOf(context).top +
          HeroMetrics.barHeight +
          CollectionColumns.barGap,
      bottom: 0,
      child: HeroMode(
        enabled: false,
        child: SongWordsColumn(
          lyrics: _lyrics,
          sung: sung,
          notice: _notice(context),
          tools: _wordsTools(),
          onLine: _onLine(showsPlayer),
          bottom: MediaQuery.viewPaddingOf(context).bottom,
        ),
      ),
    );
  }

  _WordsView? _wordsView(bool showsPlayer) => switch (_lyrics) {
    final lyrics? => (
      lyrics: lyrics,
      source: _lyricsFrom(context),
      tools: _wordsTools(),
      onLine: _onLine(showsPlayer),
    ),
    null => null,
  };

  /// Keeps the open sheet with the page: it lies on another route.
  void _tellSheet(bool showsPlayer) {
    if (_sheet.value == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _sheet.value == null) return;
      _sheet.value = _wordsView(showsPlayer) ?? _sheet.value;
    });
  }

  Future<void> _openWords(Rect from, ValueListenable<SungLine?> sung) async {
    final song = _song;
    _sheet.value = _wordsView(ref.read(playerUiEnabledProvider));
    if (_sheet.value == null) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final themes = InheritedTheme.capture(
      from: song.scrollController.position.context.storageContext,
      to: navigator.context,
    );
    final cover = _SongCover(source: song._artworkSource, small: true);
    final title = song.trackName;
    await navigator.push(
      SongWordsRoute<void>(
        from: from,
        builder: (context) => themes.wrap(
          ValueListenableBuilder(
            valueListenable: _sheet,
            builder: (context, view, _) => view == null
                ? const SizedBox.shrink()
                : SongWordsSheet(
                    from: from,
                    cover: cover,
                    title: title,
                    source: view.source,
                    lyrics: view.lyrics,
                    sung: sung,
                    tools: view.tools,
                    onLine: view.onLine,
                  ),
          ),
        ),
      ),
    );
  }

  // Downloading a gone file again.

  static DownloadItem? _downloadOf(List<DownloadItem> items, String path) {
    for (final item in items.reversed) {
      if (item.replacesMissingFile == path) return item;
    }
    return null;
  }

  /// The running download that replaces the gone file, if there is one.
  DownloadItem? _watchDownload() {
    final path = _song.cleanFilePath;
    final latest = downloadQueueProvider.select(
      (queue) => _downloadOf(queue.items, path),
    );
    ref.listen(latest, (before, now) {
      if (now?.status == DownloadStatus.completed &&
          before != null &&
          before.status != DownloadStatus.completed) {
        unawaited(_showDownloadedAgain(path, now!.filePath));
      }
    });
    final item = ref.watch(latest);
    return switch (item?.status) {
      DownloadStatus.queued ||
      DownloadStatus.downloading ||
      DownloadStatus.finalizing => item,
      _ => null,
    };
  }

  Future<void> _showDownloadedAgain(String gone, String? path) async {
    final song = _song;
    final item = path == null
        ? null
        : await ref
              .read(downloadHistoryProvider.notifier)
              .getByFilePathAsync(path);
    if (!mounted || song.cleanFilePath != gone) return;
    if (item != null) {
      final index = song._navigationIndex;
      if (index != null) song._downloadedAgain[index] = item;
      song._showSong(download: item, index: index);
      song._markMetadataChanged();
    }
    await song._checkFile(refreshCover: true);
  }
}

/// The badge after the title. One that comes later, with the file's tags,
/// [grows] beside the words, which stay as they are.
class _TitleBadge extends StatelessWidget {
  const _TitleBadge({required this.grows, required this.child});

  final bool grows;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: grows ? 0 : 1, end: 1),
    duration: MaterialMotionScope.allows(context, MaterialMotionTier.mid)
        ? MotionPace.duration(const Duration(milliseconds: 360))
        : Duration.zero,
    curve: Curves.easeOutCubic,
    child: Padding(
      padding: const EdgeInsetsDirectional.only(start: 10),
      child: child,
    ),
    builder: (context, shown, child) => Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: shown,
      heightFactor: 1,
      child: Opacity(
        opacity: shown,
        child: Transform.scale(scale: 0.4 + 0.6 * shown, child: child),
      ),
    ),
  );
}

/// A name in the header that opens its page.
class _HeaderLink extends StatefulWidget {
  const _HeaderLink(this.text, {required this.style, required this.onTap});

  final String text;
  final TextStyle style;
  final VoidCallback onTap;

  @override
  State<_HeaderLink> createState() => _HeaderLinkState();
}

class _HeaderLinkState extends State<_HeaderLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      link: true,
      child: InkWell(
        onTap: widget.onTap,
        onHover: isDesktopPlatform
            ? (hovered) => setState(() => _hovered = hovered)
            : null,
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(4),
        child: RollingWords(
          widget.text,
          maxLines: 1,
          style: _hovered
              ? widget.style.copyWith(
                  decoration: TextDecoration.underline,
                  decorationColor: widget.style.color,
                  decorationThickness: 1.5,
                )
              : widget.style,
        ),
      ),
    ),
  );
}

/// The folders over a file, one after the other.
class _PathCrumbs extends StatelessWidget {
  const _PathCrumbs(this.folders);

  final List<String> folders;

  @override
  Widget build(BuildContext context) {
    final style = SongTextStyles.label(context);
    return Wrap(
      spacing: 5,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (index, folder) in folders.indexed) ...[
          if (index > 0)
            AppIcon(
              Icons.chevron_right_rounded,
              size: 14,
              color: style.color?.withValues(alpha: 0.7),
            ),
          Text(folder, style: style),
        ],
      ],
    );
  }
}

/// Tells the cover in it that it flies, and how far it is from the list.
class _CoverOnItsWay extends InheritedWidget {
  const _CoverOnItsWay({required this.along, required super.child});

  final Animation<double> along;

  static Animation<double>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CoverOnItsWay>()?.along;

  @override
  bool updateShouldNotify(_CoverOnItsWay oldWidget) => along != oldWidget.along;
}

/// One song's cover. While its next picture is read it keeps the last one, or
/// the row's picture that flew in.
class _SongCover extends StatefulWidget {
  const _SongCover({
    required this.source,
    this.landed,
    this.gone = false,
    this.small = false,
  });

  final String? source;
  final ValueGetter<Widget?>? landed;

  /// Drains the colour of a song whose file is gone.
  final bool gone;

  /// For a thumbnail rather than the page's cover.
  final bool small;

  @override
  State<_SongCover> createState() => _SongCoverState();
}

class _SongCoverState extends State<_SongCover> {
  String? _before;

  @override
  void didUpdateWidget(_SongCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) _before = oldWidget.source;
  }

  Widget _picture(BuildContext context, String? source, Widget? meanwhile) {
    final scheme = Theme.of(context).colorScheme;
    Widget placeholder() => ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: AppIcon(
          Icons.music_note_rounded,
          size: widget.small ? 24 : 72,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    final path = source == null || isHttpCoverUrl(source)
        ? null
        : coverFilePath(source);
    // A thumbnail takes the page's decoded cover too, so it never waits.
    final width = detailHeaderCoverCacheWidth(context);
    if (source != null && isHttpCoverUrl(source)) {
      return CachedCoverImage(
        imageUrl: source,
        fit: BoxFit.cover,
        memCacheWidth: width,
        placeholder: (_, _) =>
            meanwhile ?? ColoredBox(color: scheme.surfaceContainerHigh),
        errorWidget: (_, _, _) => placeholder(),
      );
    }
    if (path == null) return placeholder();
    return Image.file(
      File(path),
      fit: BoxFit.cover,
      cacheWidth: width,
      gaplessPlayback: true,
      filterQuality: FilterQuality.low,
      frameBuilder: (_, picture, frame, _) =>
          frame == null ? meanwhile ?? picture : picture,
      errorBuilder: (_, _, _) => placeholder(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final picture = _picture(
      context,
      widget.source,
      _before == null
          ? widget.landed?.call()
          : _picture(context, _before, null),
    );
    // Between the list and the page it drains and fills with the flight.
    final along = _CoverOnItsWay.of(context) ?? kAlwaysCompleteAnimation;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: widget.gone ? 1 : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : MotionPace.duration(const Duration(milliseconds: 600)),
      child: SizedBox.expand(child: picture),
      builder: (context, drained, child) => drained == 0
          ? child!
          : AnimatedBuilder(
              animation: along,
              builder: (_, child) => ColorFiltered(
                colorFilter: _drain(drained * along.value.clamp(0, 1)),
                child: child,
              ),
              child: child,
            ),
    );
  }

  /// Greys and darkens, by [amount] from 0 to 1.
  static ColorFilter _drain(double amount) {
    final light = 1 - 0.38 * amount;
    double mix(double grey, double own) =>
        (grey * amount + own * (1 - amount)) * light;
    const r = 0.2126, g = 0.7152, b = 0.0722;
    return ColorFilter.matrix([
      ...[mix(r, 1), mix(g, 0), mix(b, 0), 0, 0],
      ...[mix(r, 0), mix(g, 1), mix(b, 0), 0, 0],
      ...[mix(r, 0), mix(g, 0), mix(b, 1), 0, 0],
      ...[0, 0, 0, 1, 0],
    ]);
  }
}
