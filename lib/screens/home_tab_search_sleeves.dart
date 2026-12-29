// ignore_for_file: invalid_use_of_protected_member
part of 'home_tab.dart';

/// Whether Search shows what it finds as a stack of sleeves, once the setting
/// asks for it; Mornye and TV always have their own lists.
bool _searchAsSleeves(BuildContext context, WidgetRef ref) =>
    _plainSearchRows(context) &&
    ref.watch(settingsProvider.select((s) => s.coverSearch));

/// What stands under the field while Search is in use.
enum _SleeveStage { idle, history, searching, answers, empty, error }

extension _HomeTabSleeves on _HomeTabState {
  /// Whether [text] is still to be looked for as it is typed.
  bool _willSearch(String text) =>
      text.length >= _HomeTabState._minLiveSearchChars &&
      _activeSearchInput != text &&
      !looksLikeUrlOrSpotifyUri(text) &&
      _isLiveSearchEnabled();

  Widget _buildSleevesPage({
    required AppMotionSpec sectionMotion,
    required ColorScheme colorScheme,
    required String searchText,
    required bool shortInput,
    required bool hasResults,
    required bool isLoading,
    required String? error,
    required bool feedExpected,
    required bool hasFeed,
    required bool nothingToSearch,
    required bool showFeedError,
  }) {
    final typed = searchText.isNotEmpty;
    final pending = _sleevesPending = typed && _willSearch(searchText);
    final showing = ref.watch(
      trackProvider.select((s) => s.isShowingRecentAccess),
    );
    final stage = !typed && !_searchFocusNode.hasFocus && !showing
        ? _SleeveStage.idle
        : !typed || shortInput
        ? _SleeveStage.history
        : isLoading
        ? _SleeveStage.searching
        : error != null
        ? _SleeveStage.error
        : hasResults
        ? _SleeveStage.answers
        : pending
        ? _SleeveStage.searching
        : _activeSearchInput == searchText
        ? _SleeveStage.empty
        : _SleeveStage.history;
    final side = searchSectionEdge(context);
    final refreshes = hasFeed || showFeedError;
    return AppRefreshIndicator(
      onRefresh: () => ref.read(exploreProvider.notifier).refresh(),
      notificationPredicate: (_) => refreshes && stage == _SleeveStage.idle,
      child: _SleevesPage(
        home: this,
        stage: stage,
        busy: isLoading || pending,
        error: error,
        idle: [
          _buildHeaderSliver(greeting: null),
          AppRefreshIndicator.sliver(enabled: refreshes),
          null,
          _buildHomeIntroSliver(
            sectionMotion: sectionMotion,
            colorScheme: colorScheme,
            screenHeight: MediaQuery.heightOf(context),
            showEmptyHomeState: nothingToSearch,
          ),
          if (showFeedError)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                child: ErrorCard(
                  inline: true,
                  error: context.l10n.searchFeedLoadFailed,
                  colorScheme: colorScheme,
                  onRetry: () => ref.read(exploreProvider.notifier).refresh(),
                ),
              ),
            ),
          if (hasFeed)
            _buildExploreSliver(colorScheme: colorScheme)
          else if (feedExpected)
            _buildExploreLoadingSliver()
          else if (!nothingToSearch)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _SleeveHistory(home: this, standing: true),
              ),
            ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}

/// One thing a search found, in the stack.
class _SleeveEntry {
  const _SleeveEntry(this.id, this.track, {this.index = -1, this.onOpen});

  final String id;

  /// Null for the sleeve that leads to every song.
  final Track? track;

  /// The place of a song among the songs.
  final int index;

  /// The page of an artist, an album or a playlist.
  final VoidCallback? onOpen;

  bool get isSong => index >= 0;
}

const double _sleeveClosed = 76;
const double _sleeveOpened = 330;
const double _sleeveOpenedTyping = 206;
const double _sleeveHistory = 49;
const double _sleeveSpine = 82;

/// The narrowest pane whose sleeves stand beside each other.
const double _sleevesAcrossMinWidth = 700;

/// Whether the sleeves stand side by side, as records on a shelf. A screen
/// held upright has more room to stack them down.
bool _sleevesAcross(BuildContext context, double width) {
  if (width < _sleevesAcrossMinWidth) return false;
  final screen = MediaQuery.sizeOf(context);
  if (screen.height > screen.width) return false;
  return screen.height >= (isDesktopPlatform ? 520 : 600);
}

/// Search as a page that opens over its feed: the field rises to the top, and
/// under it stand the songs opened last, or what was found.
class _SleevesPage extends ConsumerStatefulWidget {
  const _SleevesPage({
    required this.home,
    required this.stage,
    required this.busy,
    required this.idle,
    required this.error,
  });

  final _HomeTabState home;
  final _SleeveStage stage;

  /// Whether an answer is on its way while an older one still stands.
  final bool busy;

  /// The slivers of the page at rest. Null stands for the field.
  final List<Widget?> idle;
  final String? error;

  @override
  ConsumerState<_SleevesPage> createState() => _SleevesPageState();
}

class _SleevesPageState extends ConsumerState<_SleevesPage>
    with TickerProviderStateMixin {
  final _fieldKey = GlobalKey(debugLabel: 'search-sleeves-field');
  final _chipsKey = GlobalKey(debugLabel: 'search-sleeves-chips');

  /// Takes the field from where it was to where it is now.
  late final _travel = AnimationController(
    vsync: SteadyStartTicks(this),
    value: 1,
  );
  Rect? _travelFrom;
  double _fieldHeight = 56;

  /// 1 while Search is in use; falls to 0 as its page leaves.
  late final _shown = AnimationController(
    vsync: SteadyStartTicks(this),
    value: _active ? 1 : 0,
    duration: const Duration(milliseconds: 220),
  )..addStatusListener(_onShown);

  final _keys = FocusNode(debugLabel: 'search-sleeves');
  final _preview = ValueNotifier<int>(0);

  /// The sleeve that stands open; the first one until another is chosen.
  String? _open;
  int _openIndex = -1;
  List<Track> _tracks = const [];
  Object? _batch;
  ({SearchBehavior behavior, String selected})? _filters;
  List<_SleeveEntry> _entries = const [];
  List<String> _ids = const [];
  int _songs = 0;

  Widget? _composed;
  double _composedWidth = 0;

  /// The page as it was when Search was left.
  Widget? _leaving;
  double _leavingChipHeight = 0;
  Widget? _body;

  /// What [_body] took the place of, while it fades away under it.
  Widget? _former;
  _SleeveStage? _bodyStage;
  int _bodies = 0;
  late final _swap = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 180),
  )..addStatusListener(_onSwapped);

  Timer? _hint;

  /// The page's stage, with older answers standing in for a new search.
  late _SleeveStage _stage = widget.stage;

  _HomeTabState get home => widget.home;
  bool get _active => widget.stage != _SleeveStage.idle;
  bool get _still =>
      MaterialMotionScope.reduced(context) ||
      !TickerMode.valuesOf(context).enabled;

  @override
  void initState() {
    super.initState();
    home._searchFocusNode.addListener(_onFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = _still;
    if (_former != null && (still || !loadedFadeEnabled(context))) {
      _finishSwap();
    }
    if (!still) return;
    if (_travel.isAnimating) _travel.value = 1;
    if (_leaving != null) {
      _leaving = null;
      _shown.value = 0;
    }
  }

  /// The open sleeve makes room for the keyboard.
  void _onFocus() {
    if (!mounted || !_active) return;
    if (!home._searchFocusNode.hasFocus) _offerStroke();
    setState(() {});
  }

  @override
  void didUpdateWidget(_SleevesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final was = oldWidget.stage != _SleeveStage.idle;
    if (was == _active) return;
    if (FieldTravel.shownOf(_fieldKey) case final from?) {
      _travelFrom = from;
      _fieldHeight = from.height;
      if (_still) {
        _travel.value = 1;
      } else {
        _travel.value = 0;
        unawaited(
          _travel.animateTo(
            1,
            duration: MotionPace.duration(const Duration(milliseconds: 440)),
            curve: Curves.easeOutQuint,
          ),
        );
      }
    }
    if (_active) {
      _leaving = null;
      _shown.value = 1;
    } else {
      _finishSwap();
      _leaving = _body;
      _body = null;
      _batch = null;
      _filters = null;
      _songs = 0;
      _hint?.cancel();
      if (_still) {
        _shown.value = 0;
        _leaving = null;
      } else {
        // Retire the controls immediately, but leave the stack where it
        // stood. A larger label can make this row taller than Sort.
        final chips = _chipsKey.currentContext?.findRenderObject();
        _leavingChipHeight = chips is RenderBox && chips.hasSize
            ? chips.size.height
            : 0;
        unawaited(_shown.reverse());
      }
      _tracks = const [];
      _open = null;
    }
  }

  @override
  void dispose() {
    home._searchFocusNode.removeListener(_onFocus);
    _hint?.cancel();
    _travel.dispose();
    _shown.dispose();
    _swap.dispose();
    _keys.dispose();
    _act.dispose();
    _preview.dispose();
    _songKeys.dispose();
    super.dispose();
  }

  void _onShown(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _leaving != null) {
      setState(() => _leaving = null);
    }
  }

  void _onSwapped(AnimationStatus status) {
    if (status.isCompleted && _former != null && mounted) {
      setState(() => _former = null);
    }
  }

  void _finishSwap() {
    if (_former == null) return;
    _former = null;
    _swap.value = 1;
  }

  /// What one stage showed fades away as the next one comes in.
  void _followStage() {
    if (!_active) {
      _bodyStage = null;
      return;
    }
    if (_bodyStage == _stage) return;
    _bodyStage = _stage;
    _bodies++;
    _former = !_still && loadedFadeEnabled(context) ? _body : null;
    if (_former != null) {
      _swap.duration = MotionPace.duration(const Duration(milliseconds: 180));
      unawaited(_swap.forward(from: 0));
    } else {
      _swap.value = 1;
    }
  }

  /// Back to the page at rest, as the system's Back does.
  void _leave() {
    ref.read(previewPlayerProvider.notifier).stop();
    home._searchFocusNode.unfocus();
    home._resetSearchSurface();
    ref.read(trackProvider.notifier).setShowingRecentAccess(false);
  }

  /// An empty field, ready for other words.
  void _startOver() {
    home._resetSearchSurface();
    home._searchFocusNode.requestFocus();
  }

  // What was found.

  void _readAnswers(List<Track> tracks) {
    final wait = widget.stage == _SleeveStage.searching;
    if (_active && tracks.isNotEmpty) {
      _tracks = tracks;
    } else if (!wait) {
      _tracks = const [];
    }
    // What was found last stays until there is something else to show.
    _stage = wait && _tracks.isNotEmpty ? _SleeveStage.answers : widget.stage;
    if (_stage != _SleeveStage.answers) {
      _ids = const [];
      _entries = const [];
      _openIndex = -1;
      return;
    }
    // Choosing another sleeve or raising the keyboard changes the layout,
    // while the entries and their stable IDs still belong to the same answer.
    final batch = (_tracks, home._searchSortOption);
    final filters = ref.watch(_searchFiltersProvider);
    if (_entries.isNotEmpty && _batch == batch && _filters == filters) return;
    _filters = filters;
    final buckets = home._getSearchResultBuckets(_tracks);
    final (:behavior, :selected) = filters;
    final songs = buckets.realTracks;
    final others = [
      for (final (items, kind, _, open) in home._searchCollections(buckets))
        for (final item in items)
          _SleeveEntry('$kind:${item.id}', item, onOpen: () => open(item)),
    ];
    final songFilter = behavior.filters
        .where(
          (filter) => canonicalExtensionSearchFilterId(filter.id) == 'track',
        )
        .firstOrNull;
    // The songs would push everything else out of reach.
    const first = 10;
    final short =
        others.isNotEmpty &&
        songs.length > first + 2 &&
        songFilter != null &&
        selected != songFilter.id;
    _songs = short ? first : songs.length;
    final seen = <String, int>{};
    _entries = [
      for (final entry in [
        for (var i = 0; i < _songs; i++)
          _SleeveEntry('song:${songs[i].id}', songs[i], index: i),
        if (short)
          _SleeveEntry(
            'songs',
            null,
            onOpen: () => home._selectSearchFilter(songFilter.id),
          ),
        ...others,
      ])
        // A provider may list one thing twice.
        if (seen.update(entry.id, (n) => n + 1, ifAbsent: () => 0) case final n)
          n == 0
              ? entry
              : _SleeveEntry(
                  '${entry.id}#$n',
                  entry.track,
                  index: entry.index,
                  onOpen: entry.onOpen,
                ),
    ];
    _ids = [for (final entry in _entries) entry.id];
    if (_batch != batch) {
      _batch = batch;
      _open = null;
      _offerStroke();
    }
    final previous = _open == null ? -1 : _ids.indexOf(_open!);
    _showEntry(
      previous >= 0
          ? previous
          : _entries.indexWhere((entry) => entry.track != null),
    );
  }

  void _showEntry(int index) {
    _openIndex = index;
    _open = index < 0 ? null : _ids[index];
  }

  void _choose(int index) {
    if (index < 0 || index >= _entries.length) return;
    final entry = _entries[index];
    home._searchFocusNode.unfocus();
    if (entry.track == null) return entry.onOpen!();
    if (entry.id == _open) {
      entry.onOpen?.call();
      return;
    }
    ref.read(previewPlayerProvider.notifier).stop();
    setState(() => _showEntry(index));
  }

  String? get _service {
    final state = ref.read(trackProvider);
    return state.searchExtensionId ?? state.searchSource;
  }

  void _download(Track track, {bool forceQualityPicker = false}) =>
      downloadSingleTrack(
        context,
        ref,
        track,
        recommendedService: _service,
        forceQualityPicker: forceQualityPicker,
        // The sleeve itself shows it.
        announce: false,
      );

  bool _canTake(int index) {
    final entry = _entries[index];
    final track = entry.track;
    return entry.isSong &&
        track != null &&
        !ref
            .read(downloadQueueLookupProvider)
            .byTrackId
            .containsKey(track.id) &&
        !ref.read(_historyOf(entry));
  }

  ProviderListenable<bool> _historyOf(_SleeveEntry entry) =>
      home._historySnapshot.pagedHistoryFor(
        home._getSearchResultBuckets(_tracks).realTracks,
      )(entry.index);

  void _take(List<int> indexes) {
    final tracks = [for (final i in indexes) _entries[i].track!];
    ref.read(settingsProvider.notifier).setSearchStrokeHintSeen();
    if (tracks.length == 1) return _download(tracks.single);
    unawaited(
      queueTracksSkippingDownloaded(
        context,
        ref,
        tracks,
        artistNameForPicker: home._urlController.text.trim(),
        recommendedService: _service,
        // The sleeves themselves show it.
        announce: false,
      ),
    );
  }

  /// Says once that several songs can be taken in one stroke.
  void _offerStroke() {
    if (_songs < 4 || ref.read(settingsProvider).searchStrokeHintSeen) return;
    _hint?.cancel();
    _hint = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted || _stage != _SleeveStage.answers) return;
      if (home._searchFocusNode.hasFocus ||
          !TickerMode.getValuesNotifier(context).value.enabled) {
        return;
      }
      ref.read(settingsProvider.notifier).setSearchStrokeHintSeen();
      showAppSnackBar(
        context,
        content: Text(
          isDesktopPlatform
              ? context.l10n.searchDragToTake
              : context.l10n.searchHoldToTake,
        ),
      );
    });
  }

  void _menuOf(int index, Offset position, {bool held = false}) {
    final track = _entries[index].track;
    if (track == null) return;
    final entry = _entries[index];
    final onSaveCover = track.coverUrl?.isNotEmpty == true
        ? () => unawaited(home._saveSearchResultCover(track))
        : null;
    if (entry.isSong) {
      TrackCollectionQuickActions.showTrackOptionsSheet(
        context,
        ref,
        track,
        position: position,
        held: held,
        hasLocalPlaybackCandidate: ref.read(_historyOf(entry)),
        onSaveCover: onSaveCover,
      );
    } else if (isDesktopPlatform) {
      unawaited(
        showContextMenu(
          context,
          position: position,
          subject: MenuSubject(
            title: track.name,
            subtitle: _CollectionItemWidget.subtitleOf(context, track),
            art: track.coverUrl,
            round: track.isArtistItem,
          ),
          groups: _openMenuGroups(
            context,
            onOpen: entry.onOpen!,
            onSaveCover: onSaveCover,
          ),
        ),
      );
    } else {
      onSaveCover?.call();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!node.hasPrimaryFocus || event is KeyUpEvent || _entries.isEmpty) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final ltr = Directionality.of(context) == TextDirection.ltr;
    if (key == LogicalKeyboardKey.arrowDown ||
        key ==
            (ltr
                ? LogicalKeyboardKey.arrowRight
                : LogicalKeyboardKey.arrowLeft)) {
      _choose(math.min(_entries.length - 1, _openIndex + 1));
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key ==
            (ltr
                ? LogicalKeyboardKey.arrowLeft
                : LogicalKeyboardKey.arrowRight)) {
      if (_openIndex <= 0) {
        home._searchFocusNode.requestFocus();
      } else {
        _choose(_openIndex - 1);
      }
    } else if (event is KeyDownEvent && key == LogicalKeyboardKey.enter) {
      final entry = _entries[math.max(0, _openIndex)];
      entry.isSong ? _act.value++ : entry.onOpen?.call();
    } else if (event is KeyDownEvent && key == LogicalKeyboardKey.space) {
      _preview.value++;
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Counts presses of Enter, which the open sleeve's button answers.
  final _act = ValueNotifier<int>(0);

  /// What Enter and Space do for the song that stands open.
  final _songKeys = ValueNotifier<_SongKeys>((enter: '', previews: false));

  // The page.

  @override
  Widget build(BuildContext context) {
    _composed = null;
    _readAnswers(ref.watch(trackProvider.select((s) => s.tracks)));
    _followStage();
    // The keyboard's rise changes only the height, which no part here reads.
    return LayoutBuilder(
      builder: (context, box) {
        if (_composed == null || _composedWidth != box.maxWidth) {
          _composedWidth = box.maxWidth;
          _composed = _compose(box.maxWidth);
        }
        return _composed!;
      },
    );
  }

  bool _across(double width) => _sleevesAcross(context, width);

  Widget _compose(double width) {
    final active = _active;
    if (active) _body = _buildBody(width);
    final body = active ? _body : _leaving;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: active,
          child: IgnorePointer(ignoring: active, child: _buildIdle(width)),
        ),
        if (body != null)
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _leave,
            },
            child: _buildLayer(width, body, active: active),
          ),
      ],
    );
  }

  Widget _buildIdle(double width) {
    final side = searchSectionEdge(context);
    final active = _active;
    return CustomScrollView(
      controller: home._homeScrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        for (final sliver in widget.idle)
          if (sliver == null)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                child: active ? SizedBox(height: _fieldHeight) : _buildField(),
              ),
            )
          else
            SliverAnimatedOpacity(
              opacity: active ? 0 : 1,
              duration: _still
                  ? Duration.zero
                  : MotionPace.duration(const Duration(milliseconds: 200)),
              // Its own motion rests while the sleeves cover it. Not the whole
              // page is kept from the focus: the field has it as it leaves.
              sliver: ExcludeFocus(
                excluding: active,
                child: TickerMode(enabled: !active, child: sliver),
              ),
            ),
      ],
    );
  }

  Widget _buildField() => FieldTravel(
    key: _fieldKey,
    from: _travelFrom,
    travel: _travel,
    child: AppSearchField(
      controller: home._urlController,
      samplesBackdrop: false,
      focusNode: home._searchFocusNode,
      hintText: home._getSearchHint(),
      clearTooltip: context.l10n.dialogClear,
      onClear: _startOver,
      prefixIcon: GlyphSwap(
        value: _active,
        child: _active
            ? AppIconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: _leave,
              )
            : const AppIcon(Icons.search),
      ),
      suffixIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!_active &&
              home._urlController.text.isEmpty &&
              _plainSearchRows(context))
            _FeedSourceButton(onChanged: () => home._feedCover.value = null),
          GlyphSwap(
            value: home._urlController.text.isEmpty,
            child: home._urlController.text.isEmpty
                ? AppIconButton(
                    key: home._microphoneKey,
                    icon: const AppIcon.adaptive(Icons.mic),
                    onPressed: home._openMusicRecognition,
                    tooltip: context.l10n.recognizeSearchTooltip,
                  )
                : AppIconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: _startOver,
                    tooltip: context.l10n.dialogClear,
                  ),
          ),
          _FollowTone(
            cover: _openCover,
            child: _SearchProviderDropdown(
              badgeBusy: widget.busy,
              onProviderChanged: () => home._onSearchProviderChanged(),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      onSubmitted: (_) {
        home._onSearchSubmitted();
        if (isDesktopPlatform) _keys.requestFocus();
      },
    ),
  );

  /// The cover whose colour the chips and the badge take.
  String? get _openCover =>
      _openIndex < 0 ? null : _entries[_openIndex].track?.coverUrl;

  /// One stage under the field. The same boxes hold it while it fades away,
  /// so its sleeves stay as they stood.
  Widget _bodyLayer(
    Widget body,
    int id, {
    required bool shown,
    bool active = false,
  }) => IgnorePointer(
    key: ValueKey(id),
    ignoring: !shown,
    child: ExcludeSemantics(
      excluding: !shown,
      child: ExcludeFocus(
        excluding: !shown,
        child: FadeTransition(
          opacity: shown ? kAlwaysCompleteAnimation : ReverseAnimation(_swap),
          child: TickerMode(enabled: active, child: body),
        ),
      ),
    ),
  );

  Widget _buildLayer(double width, Widget body, {required bool active}) {
    final titleBar = desktopTitleBarInContentFor(context)
        ? desktopTitleBarHeightFor(context)
        : 0.0;
    final top = math.max(MediaQuery.paddingOf(context).top, titleBar) + 8;
    final wide = _across(width);
    final side = wide ? 24.0 : 16.0;
    final field = active ? _buildField() : SizedBox(height: _fieldHeight);
    final controls = _chips;
    final chips = controls != null
        ? _FollowTone(cover: _openCover, child: controls)
        : !active && _leavingChipHeight > 0
        ? SizedBox(height: _leavingChipHeight)
        : null;
    // A row for both once the chips keep most of it.
    final beside = wide || width >= 640;
    final leaves = IgnorePointer(
      ignoring: !active,
      child: AnimatedBuilder(
        animation: _shown,
        builder: (context, child) => Opacity(
          opacity: _shown.value,
          child: Transform.translate(
            offset: Offset(0, (1 - _shown.value) * 40),
            child: child,
          ),
        ),
        child: ExcludeSemantics(
          excluding: !active,
          child: ExcludeFocus(
            excluding: !active,
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                if (_former case final former?)
                  _bodyLayer(former, _bodies - 1, shown: false),
                _bodyLayer(body, _bodies, shown: true, active: active),
              ],
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: top),
        if (beside)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: Row(
              spacing: 16,
              children: [
                SizedBox(
                  width: math.min(
                    480,
                    chips != null ? width * .42 : width * .6,
                  ),
                  child: field,
                ),
                if (chips != null) Expanded(child: chips),
              ],
            ),
          )
        else ...[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: field,
          ),
          if (chips != null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: EdgeInsetsDirectional.only(start: side, end: 8),
              child: chips,
            ),
          ],
        ],
        SizedBox(height: wide ? 20 : 12),
        Expanded(child: leaves),
      ],
    );
  }

  /// The kinds the extension can look for, and Sort.
  Widget? get _chips {
    if (_stage == _SleeveStage.history || !_active) return null;
    final (:behavior, :selected) = ref.read(_searchFiltersProvider);
    final sorted = home._searchSortOption != HomeSearchSortOption.defaultOrder;
    final chips = [
      if (behavior.filters.isNotEmpty) ('all', context.l10n.historyFilterAll),
      for (final filter in behavior.filters)
        if (filter.id != 'all') (filter.id, home._searchFilterLabel(filter)),
    ];
    if (chips.isEmpty && _entries.length < 2) return null;
    return Row(
      key: _chipsKey,
      children: [
        // As tall as Sort, so nothing moves when that joins.
        const SizedBox(height: 48),
        Expanded(
          child: ScrollEdgeFade(
            axis: Axis.horizontal,
            size: 28,
            fadeContent: true,
            leading: true,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  for (final (id, label) in chips)
                    AppChoiceChip(
                      label: Text(label),
                      selected: selected == id,
                      onSelected: (_) => home._selectSearchFilter(id),
                      singleChoice: true,
                    ),
                ],
              ),
            ),
          ),
        ),
        if (_entries.length > 1)
          AppIconButton(
            icon: const Icon(Icons.sort),
            isSelected: sorted,
            tooltip: sorted
                ? home._sortOptionLabel(home._searchSortOption)
                : context.l10n.searchSortTitle,
            onPressed: () =>
                home._showSortOptions(Theme.of(context).colorScheme),
          ),
      ],
    );
  }

  Widget _buildBody(double width) => switch (_stage) {
    _SleeveStage.idle => const SizedBox.shrink(),
    _SleeveStage.history => _buildHistory(width),
    _SleeveStage.searching => Align(
      alignment: const Alignment(0, -.5),
      child: _Arriving(
        child: AppLoadingIndicator(
          size: _across(width) ? 168 : 132,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    ),
    _SleeveStage.answers => _buildAnswers(width),
    _SleeveStage.empty => _buildEmpty(),
    _SleeveStage.error => SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, context.navBarBottomInset + 16),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: home._buildErrorWidget(
            widget.error ?? '',
            Theme.of(context).colorScheme,
          ),
        ),
      ),
    ),
  };

  /// Nothing by that name, and the other extensions that could know it.
  Widget _buildEmpty() {
    final current = ref.read(_searchExtensionProvider)?.id;
    final others = ref
        .read(extensionProvider)
        .extensions
        .where((e) => e.enabled && e.hasCustomSearch && e.id != current)
        .take(3);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 24, 24, context.navBarBottomInset + 24),
      child: _Arriving(
        child: Column(
          spacing: 20,
          children: [
            home._buildEmptySearchResultWidget(
              ref,
              Theme.of(context).colorScheme,
            ),
            if (others.isNotEmpty)
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final extension in others)
                    ExpressiveButton(
                      tonal: true,
                      onPressed: () {
                        if (!_active || _stage != _SleeveStage.empty) return;
                        ref
                            .read(settingsProvider.notifier)
                            .setSearchProvider(extension.id);
                        home._onSearchProviderChanged();
                      },
                      icon: const Icon(Icons.manage_search),
                      child: Text(
                        context.l10n.searchTryProvider(extension.displayName),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnswers(double width) {
    final across = _across(width);
    final media = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(20) / 20;
    final typing = home._searchFocusNode.hasFocus && !isDesktopPlatform;
    final bottom = context.navBarBottomInset;
    final closed = across
        ? _sleeveSpine * scale.clamp(1.0, 1.6)
        : math.max(_sleeveClosed, 43 * scale + 30);
    // A phone on its side keeps the next sleeve in sight.
    final full = across
        ? (media.height * .72).clamp(440.0, 600.0)
        : (media.height * .5).clamp(190.0, _sleeveOpened) + (scale - 1) * 110;
    final opened = across
        ? math.min(full, width - 24 - 2 * closed)
        : typing
        ? math.min(full, _sleeveOpenedTyping + (scale - 1) * 110)
        : full;
    final localLibrary = ref.read(settingsProvider);
    // As it leaves, the stack still builds what this search found.
    final entries = _entries;
    // A finger already down when Back was tapped can still send events.
    bool current() => mounted && _active && identical(entries, _entries);
    void menu(int index, Offset position, {bool held = false}) {
      if (current()) _menuOf(index, position, held: held);
    }

    final history = home._historySnapshot.pagedHistoryFor(
      home._getSearchResultBuckets(_tracks).realTracks,
    );
    final stack = SleeveStack(
      key: ValueKey(('answers', across)),
      ids: _ids,
      batch: _batch,
      axis: across ? Axis.horizontal : Axis.vertical,
      closed: closed,
      opened: opened,
      fullOpened: full,
      open: _openIndex < 0 ? null : _openIndex,
      endInset: across ? 24 : bottom,
      canPick: (index) => current() && _canTake(index),
      onPicked: (indexes) {
        if (current()) _take(indexes);
      },
      onHeld: (index, position) => menu(index, position, held: true),
      itemBuilder: (context, index, view) {
        final entry = entries[index];
        final face = entry.track == null
            ? _buildMoreSleeve(entry, view, index)
            : entry.isSong
            ? _SongSleeve(
                key: ValueKey(entry.id),
                track: entry.track!,
                view: view,
                second: index.isOdd,
                history: history(entry.index),
                showLocalLibraryIndicator:
                    localLibrary.localLibraryEnabled &&
                    localLibrary.localLibraryShowDuplicates,
                searchExtensionId: ref.read(trackProvider).searchExtensionId,
                act: _act,
                preview: _preview,
                keys: _songKeys,
                onTap: entry.id == _open ? null : () => _choose(index),
                onDownload: ({bool forceQualityPicker = false}) {
                  if (current()) {
                    _download(
                      entry.track!,
                      forceQualityPicker: forceQualityPicker,
                    );
                  }
                },
                onMenu: (position) => menu(index, position),
              )
            : _buildPageSleeve(entry, view, index);
        return DesktopContextMenuRegion(
          onContextMenu: entry.track == null
              ? null
              : (position) => menu(index, position),
          child: face,
        );
      },
    );
    return Focus(
      focusNode: _keys,
      onKeyEvent: _onKey,
      child: !across
          ? stack
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 24),
                    child: stack,
                  ),
                ),
                if (isDesktopPlatform)
                  _SleeveKeys(
                    song:
                        entries.isEmpty ||
                            !entries[math.max(0, _openIndex)].isSong
                        ? null
                        : _songKeys,
                  ),
                SizedBox(height: bottom + (isDesktopPlatform ? 12 : 20)),
              ],
            ),
    );
  }

  Widget _buildMoreSleeve(_SleeveEntry entry, SleeveView view, int index) {
    final l10n = context.l10n;
    final label = l10n.searchShowAllCategory(l10n.searchSongs);
    return SleeveFace(
      view: view,
      title: label,
      subtitle: '',
      cover: null,
      second: index.isOdd,
      fallbackIcon: Icons.queue_music,
      semanticLabel: label,
      onTap: entry.onOpen!,
      closedEnd: (context, tone) => SleeveRoundButton(
        tone: tone,
        action: SleeveAction.open,
        label: label,
        onPressed: entry.onOpen,
      ),
    );
  }

  /// An artist, an album or a playlist: its one button opens it.
  Widget _buildPageSleeve(_SleeveEntry entry, SleeveView view, int index) {
    final l10n = context.l10n;
    final item = entry.track!;
    final (kind, icon) = item.isArtistItem
        ? (l10n.recentTypeArtist, Icons.person)
        : item.isPlaylistItem
        ? (l10n.recentTypePlaylist, Icons.playlist_play)
        : (l10n.recentTypeAlbum, Icons.album);
    final by = item.artistName.trim();
    return SleeveFace(
      view: view,
      title: item.name,
      subtitle: by.isEmpty || by == item.name ? kind : '$kind · $by',
      cover: item.coverUrl,
      second: index.isOdd,
      fallbackIcon: icon,
      onTap: () => _choose(index),
      closedEnd: (context, tone) => SleeveRoundButton(
        tone: tone,
        action: SleeveAction.open,
        label: '${l10n.desktopMenuOpen}: ${item.name}',
        onPressed: entry.onOpen,
      ),
      openFoot: (context, tone) => Align(
        alignment: AlignmentDirectional.centerEnd,
        child: SleevePillButton(
          tone: tone,
          action: SleeveAction.open,
          label: l10n.desktopMenuOpen,
          semanticLabel: '${l10n.desktopMenuOpen}: ${item.name}',
          onPressed: entry.onOpen,
        ),
      ),
    );
  }

  Widget _buildHistory(double width) {
    final bottom = context.navBarBottomInset;
    return Stack(
      fit: StackFit.expand,
      children: [
        _SleeveHistory(home: home, endInset: 76 + bottom),
        Positioned(
          left: 0,
          right: 0,
          bottom: 10 + bottom,
          child: _Arriving(
            child: _HistoryActions(
              home: home,
              start: _sleevesAcross(context, width) ? 24 : 16,
            ),
          ),
        ),
      ],
    );
  }
}

/// What Enter does for a song, and whether Space plays a preview of it.
typedef _SongKeys = ({String enter, bool previews});

/// The keys that work the shelf on a computer.
class _SleeveKeys extends StatelessWidget {
  const _SleeveKeys({required this.song});

  /// Null where an artist, an album or a playlist stands open.
  final ValueListenable<_SongKeys>? song;

  @override
  Widget build(BuildContext context) => switch (song) {
    null => _build(context, (
      enter: context.l10n.desktopMenuOpen,
      previews: false,
    )),
    final song => ValueListenableBuilder(
      valueListenable: song,
      builder: (context, keys, _) => _build(context, keys),
    ),
  };

  Widget _build(BuildContext context, _SongKeys keys) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(28, 14, 28, 0),
        child: Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            for (final (key, does) in [
              (null, l10n.searchKeyChoose),
              if (keys.enter.isNotEmpty) ('Enter', keys.enter),
              if (keys.previews) ('Space', l10n.previewPlay),
            ])
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      child: key == null
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 4,
                              children: [
                                for (final icon in const [
                                  Icons.arrow_back,
                                  Icons.arrow_forward,
                                ])
                                  Icon(
                                    icon,
                                    size: 16,
                                    color: theme.colorScheme.onSurface,
                                  ),
                              ],
                            )
                          : Text(
                              key,
                              style: style?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                    ),
                  ),
                  Text(does, style: style),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// A song in the stack. Its one button downloads it, stops that, tries again
/// or plays it, whichever comes next.
class _SongSleeve extends ConsumerStatefulWidget {
  const _SongSleeve({
    super.key,
    required this.track,
    required this.view,
    required this.second,
    required this.history,
    required this.showLocalLibraryIndicator,
    required this.searchExtensionId,
    required this.act,
    required this.preview,
    required this.keys,
    required this.onTap,
    required this.onDownload,
    required this.onMenu,
  });

  final Track track;
  final SleeveView view;
  final bool second;
  final ProviderListenable<bool> history;
  final bool showLocalLibraryIndicator;
  final String? searchExtensionId;

  /// Presses of Enter and Space, which the open sleeve answers.
  final ValueListenable<int> act;
  final ValueListenable<int> preview;

  /// Where the open sleeve says what those keys do.
  final ValueNotifier<_SongKeys> keys;

  /// Null while it stands open.
  final VoidCallback? onTap;
  final void Function({bool forceQualityPicker}) onDownload;
  final ValueChanged<Offset> onMenu;

  @override
  ConsumerState<_SongSleeve> createState() => _SongSleeveState();
}

class _SongSleeveState extends ConsumerState<_SongSleeve> {
  VoidCallback? _press;
  VoidCallback? _previewPress;

  bool get _open => widget.onTap == null;

  @override
  void initState() {
    super.initState();
    widget.act.addListener(_onAct);
    widget.preview.addListener(_onPreview);
  }

  @override
  void dispose() {
    widget.act.removeListener(_onAct);
    widget.preview.removeListener(_onPreview);
    super.dispose();
  }

  void _onAct() {
    if (_open) _press?.call();
  }

  void _onPreview() {
    if (_open) _previewPress?.call();
  }

  String _does = '';

  /// After the frame, when the preview's button is known too.
  void _tellKeys() {
    if (!_open || !isDesktopPlatform) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_open) return;
      widget.keys.value = (enter: _does, previews: _previewPress != null);
    });
  }

  /// The quality a download takes, in the words of the picker; null without
  /// a choice to make here.
  String? _quality() {
    if (ref.watch(settingsProvider.select((s) => s.askQualityBeforeDownload))) {
      return null;
    }
    final (service, chosen) = ref.watch(
      settingsProvider.select((s) => (s.defaultService, s.audioQuality)),
    );
    final extensions = ref.watch(extensionProvider);
    final id = resolveEffectiveDownloadService(service, extensions);
    if (id.isEmpty) return null;
    final option = extensions.extensions
        .where((extension) => extension.id == id)
        .firstOrNull
        ?.qualityOptions
        .where((quality) => quality.id == chosen)
        .firstOrNull;
    return option == null ? '' : qualityOptionDisplay(context, option).label;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final track = widget.track;
    final (
      :action,
      :owned,
      current: _,
      playing: _,
      :isInLocalLibrary,
      :press,
    ) = _watchOnlineSong(
      context,
      ref,
      track,
      history: widget.history,
      showLocalLibraryIndicator: widget.showLocalLibraryIndicator,
      onDownload: widget.onDownload,
    );
    _press = press;
    _previewPress = null;
    final (label, does) = switch (action) {
      SleeveAction.get => (l10n.dialogDownload, l10n.dialogDownload),
      SleeveAction.waiting => (
        l10n.desktopDownloadsQueued,
        l10n.desktopDownloadsCancel,
      ),
      SleeveAction.loading => ('', l10n.desktopDownloadsCancel),
      SleeveAction.retry => (l10n.dialogRetry, l10n.dialogRetry),
      SleeveAction.pause => (l10n.actionPause, l10n.actionPause),
      _ => (l10n.tooltipPlay, l10n.tooltipPlay),
    };
    final semantic = '$does: ${track.name}';
    _does = does;
    _tellKeys();
    Widget withProgress(Widget Function(double progress) builder) =>
        action != SleeveAction.loading
        ? builder(0)
        : Consumer(
            builder: (_, ref, _) =>
                builder(_watchDownloadProgress(ref, track.id)),
          );

    final facts = _plainTrackFacts(context, track, inLibrary: isInLocalLibrary);
    return SleeveFace(
      view: widget.view,
      title: track.name,
      subtitle: track.artistName,
      cover: track.coverUrl,
      second: widget.second,
      semanticAction: _open ? null : l10n.desktopMenuOpen,
      onTap: widget.onTap,
      onMenu: () => _showMenu(context),
      band: action != SleeveAction.loading
          ? null
          : (context, tone) => withProgress(
              (progress) => SleeveFill(
                value: progress,
                axis: widget.view.axis == Axis.vertical
                    ? Axis.horizontal
                    : Axis.vertical,
                child: ColoredBox(color: tone.strong.withValues(alpha: .34)),
              ),
            ),
      closedEnd: (context, tone) => ListenableBuilder(
        listenable: widget.view.pose.selection,
        builder: (context, _) => withProgress(
          (progress) => SleeveRoundButton(
            tone: tone,
            action: action,
            progress: progress,
            strong: widget.view.pose.picked,
            label: semantic,
            // The number is no button to stop by mistake: it opens the song.
            onPressed: action.busy ? widget.onTap : press,
          ),
        ),
      ),
      openCorner: (context, tone) => AppIconButton(
        // The tone behind it, or it is lost on a light cover.
        icon: DecoratedBox(
          decoration: BoxDecoration(
            color: tone.fill.withValues(alpha: .72),
            shape: BoxShape.circle,
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(Icons.more_vert, color: tone.ink),
          ),
        ),
        tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
        onPressed: () => _showMenu(context),
      ),
      openTitle: (context, style) => ExplicitTrackTitle(
        title: track.name,
        explicit: track.isExplicit,
        style: style,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        colorScheme: Theme.of(
          context,
        ).colorScheme.copyWith(onSurfaceVariant: style.color),
      ),
      openDetail: (context, style) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClickableArtistName(
            artistName: track.artistName,
            artistId: track.artistId,
            coverUrl: track.coverUrl,
            extensionId: track.source ?? widget.searchExtensionId,
            style: style,
          ),
          if (facts != null)
            Text(
              facts,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.copyWith(fontSize: 13),
            ),
        ],
      ),
      openFoot: (context, tone) => Row(
        children: [
          if (!owned)
            PreviewButton(
              track: track,
              builder: (context, status, onPressed) {
                _previewPress = onPressed;
                _tellKeys();
                final on =
                    status == PreviewStatus.playing ||
                    status == PreviewStatus.loading;
                return SleeveRoundButton(
                  tone: tone,
                  size: sleeveWideButton,
                  action: on ? SleeveAction.pause : SleeveAction.play,
                  quiet: true,
                  working: status == PreviewStatus.loading,
                  label: on ? l10n.previewStop : l10n.previewPlay,
                  onPressed: onPressed,
                );
              },
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Consumer(
                builder: (context, ref, _) {
                  final again = ref.watch(
                    settingsProvider.select(
                      (s) => s.allowQualityVariants || !s.deduplicateDownloads,
                    ),
                  );
                  final quality =
                      action == SleeveAction.get ||
                          (action == SleeveAction.play && again)
                      ? _quality()
                      : null;
                  return withProgress(
                    (progress) => SleevePillButton(
                      tone: tone,
                      action: action,
                      label: action == SleeveAction.loading
                          ? '${(progress * 100).round()}%'
                          : label,
                      semanticLabel: semantic,
                      progress: progress,
                      onPressed: press,
                      menu: quality == null
                          ? null
                          : SleevePillMenu(
                              label: action == SleeveAction.get ? quality : '',
                              semanticLabel: l10n.downloadSelectQuality,
                              onPressed: () =>
                                  widget.onDownload(forceQualityPicker: true),
                            ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showMenu(BuildContext context) => widget.onMenu(
    (isDesktopPlatform ? contextMenuPositionBelow(context) : null) ??
        contextMenuOriginOf(context) ??
        Offset.zero,
  );
}

// Back keeps the last layer alive for the fade. IgnorePointer stops new
// touches, but a button pressed before Back can still receive the release.
bool _historyVisible(BuildContext context) =>
    context.mounted && TickerMode.getValuesNotifier(context).value.enabled;

/// What was opened last, as narrow sleeves with a name each.
class _SleeveHistory extends ConsumerWidget {
  const _SleeveHistory({
    required this.home,
    this.endInset = 0,
    this.standing = false,
  });

  final _HomeTabState home;
  final double endInset;

  /// Part of a page that scrolls, at its own height.
  final bool standing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(recentAccessViewProvider);
    final items = view.uniqueItems;
    if (items.isEmpty) return _buildEmpty(context, ref, view);
    final scale = MediaQuery.textScalerOf(context).scale(18) / 18;
    final step = math.max(_sleeveHistory, 22 * scale + 24);
    return LayoutBuilder(
      builder: (context, box) {
        final across = _sleevesAcross(context, box.maxWidth);
        final spine = across
            ? math.max(
                72 * scale,
                math.min(168.0, (box.maxWidth - 48) / items.length),
              )
            : step;
        const end = 58.0;
        final whole = across ? 340.0 : items.length * step + end;
        final stack = SleeveStack(
          key: ValueKey(('history', across)),
          ids: [for (final item in items) item.recentKey],
          axis: across ? Axis.horizontal : Axis.vertical,
          closed: spine,
          endInset: endInset,
          lastTail: end,
          physics: standing && !across
              ? const NeverScrollableScrollPhysics()
              : null,
          onHeld: isDesktopPlatform
              ? null
              : (index, _) {
                  if (_historyVisible(context)) _saveCover(items[index]);
                },
          itemBuilder: (context, index, sleeve) =>
              _buildItem(context, view, items[index], sleeve, index),
        );
        final placed = across
            ? Padding(
                padding: EdgeInsetsDirectional.only(
                  start: 24,
                  bottom: standing ? 0 : 88 + context.navBarBottomInset,
                ),
                child: stack,
              )
            : stack;
        return standing ? SizedBox(height: whole, child: placed) : placed;
      },
    );
  }

  void _saveCover(RecentAccessItem item) => unawaited(
    saveCoverArt(
      home.context,
      home.ref,
      coverUrl: item.imageUrl,
      baseName: item.subtitle == null
          ? item.name
          : '${item.subtitle} - ${item.name}',
    ),
  );

  Widget _buildItem(
    BuildContext context,
    _RecentAccessView view,
    RecentAccessItem item,
    SleeveView sleeve,
    int index,
  ) {
    final (icon, type) = home._recentAccessType(item);
    final path = view.downloadFilePathByRecentKey[item.recentKey];
    void remove() {
      if (_historyVisible(context)) home._removeRecentAccessItem(item);
    }

    void open() {
      if (!_historyVisible(context)) return;
      unawaited(home._navigateToRecentItem(item, filePath: path));
    }

    final face = _DownloadedCoverSource(
      downloadedFilePath: item.providerId == 'download' ? path : null,
      remoteUrl: item.imageUrl,
      builder: (context, embedded) => SleeveFace(
        view: sleeve,
        compact: true,
        title: item.name,
        subtitle: home._recentAccessSubtitle(item, type),
        cover: embedded ?? item.imageUrl,
        second: index.isOdd,
        fallbackIcon: icon,
        onTap: open,
        closedEnd: (context, tone) => SizedBox.square(
          dimension: 40,
          child: AppIconButton(
            tooltip: context.l10n.actionDismiss,
            padding: EdgeInsets.zero,
            // The tone behind it, or it is lost on a light cover.
            icon: DecoratedBox(
              decoration: BoxDecoration(
                color: tone.fill.withValues(alpha: .72),
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Icon(Icons.close, size: 16, color: tone.ink),
              ),
            ),
            onPressed: remove,
          ),
        ),
      ),
    );
    return DesktopContextMenuRegion(
      onContextMenu: (position) => showContextMenu(
        context,
        position: position,
        subject: MenuSubject(
          title: item.name,
          subtitle: home._recentAccessSubtitle(item, type),
          art: item.imageUrl,
          round: item.type == RecentAccessType.artist,
        ),
        groups: [
          [
            ..._openMenuGroups(
              context,
              onOpen: open,
              onSaveCover: item.imageUrl?.isNotEmpty == true
                  ? () => _saveCover(item)
                  : null,
            ).single,
            ContextMenuAction(
              icon: Icons.close,
              label: context.l10n.dialogRemove,
              onSelected: remove,
            ),
          ],
        ],
      ),
      child: face,
    );
  }

  Widget _buildEmpty(
    BuildContext context,
    WidgetRef ref,
    _RecentAccessView view,
  ) => Padding(
    padding: EdgeInsets.symmetric(horizontal: searchSectionEdge(context)),
    child: Align(
      alignment: Alignment.topCenter,
      heightFactor: standing ? 1 : null,
      child: EmptyState(
        inline: true,
        icon: view.hasHiddenDownloads ? Icons.visibility_off : Icons.history,
        title: context.l10n.recentEmpty,
        action: view.hasHiddenDownloads
            ? ExpressiveButton(
                tonal: true,
                onPressed: () {
                  if (!_historyVisible(context)) return;
                  ref
                      .read(recentAccessProvider.notifier)
                      .clearHiddenDownloads();
                },
                icon: const Icon(Icons.visibility, size: 18),
                child: Text(context.l10n.recentShowAllDownloads),
              )
            : null,
      ),
    ),
  );
}

/// The other ways in, above the keyboard, and the way to forget it all.
class _HistoryActions extends ConsumerWidget {
  const _HistoryActions({required this.home, required this.start});

  final _HomeTabState home;
  final double start;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final any = ref.watch(
      recentAccessViewProvider.select((view) => view.uniqueItems.isNotEmpty),
    );
    Widget action(IconData icon, String label, VoidCallback? onTap) =>
        ExpressivePressable(
          color: scheme.surfaceContainerHigh,
          shape: const StadiumBorder(),
          pressedShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          onTap: onTap == null
              ? null
              : () {
                  if (_historyVisible(context)) onTap();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 18, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Icon(icon, size: 20, color: scheme.primary),
                  Text(
                    label,
                    style: Theme.of(
                      context,
                    ).textTheme.labelLarge?.copyWith(color: scheme.onSurface),
                  ),
                ],
              ),
            ),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: start),
      child: Row(
        spacing: 8,
        children: [
          action(
            Icons.content_paste,
            l10n.searchPasteLink,
            home._pasteFromClipboard,
          ),
          action(
            Icons.file_upload_outlined,
            l10n.searchImportList,
            home._isCsvImporting
                ? null
                : () => home._importCsv(home.context, home.ref),
          ),
          if (any)
            action(
              Icons.delete_sweep_outlined,
              l10n.dialogClearAll,
              home._confirmClearRecentAccess,
            ),
        ],
      ),
    );
  }
}

/// Comes in as its page does: a little up, and out of nothing.
class _Arriving extends StatelessWidget {
  const _Arriving({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MaterialMotionScope.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MotionPace.duration(const Duration(milliseconds: 420)),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.scale(scale: .6 + .4 * t, child: child),
      ),
      child: child,
    );
  }
}

/// Gives the controls over the stack the tone of the open sleeve.
class _FollowTone extends StatelessWidget {
  const _FollowTone({required this.cover, required this.child});

  final String? cover;
  final Widget child;

  @override
  Widget build(BuildContext context) => CoverSourceColorBuilder(
    imageSource: cover,
    builder: (context, source) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final tone = cover == null || source == null
          ? null
          : SleeveTone.of(scheme, source);
      return AnimatedTheme(
        duration: MaterialMotionScope.reduced(context)
            ? Duration.zero
            : MotionPace.duration(const Duration(milliseconds: 260)),
        data: tone == null
            ? theme
            : theme.copyWith(
                colorScheme: scheme.copyWith(
                  secondaryContainer: tone.strong,
                  onSecondaryContainer: tone.onStrong,
                ),
              ),
        child: child,
      );
    },
  );
}
