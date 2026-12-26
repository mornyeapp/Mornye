import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/playlist_pocket/library_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/new_playlist_form.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_body_fade.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_flight.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_motion.dart';
import 'package:mornye/widgets/sheet_pages.dart';

final _log = AppLogger('PlaylistPockets');
const _newId = '';

/// A playlist in the sheet. The sheet keeps its own count and covers, so a
/// pocket changes as its songs land and never while they are on their way.
class _Pocket {
  _Pocket({
    required this.id,
    required this.name,
    required this.count,
    required this.held,
    this.custom,
    this.first,
    this.fresh = false,
    this.initiallyChecked = false,
    List<Track> newest = const [],
    PocketMotion? motion,
  }) : _newest = newest,
       _motion = motion;

  final String id;
  final String name;
  late final searchName = ' ${name.toLowerCase()}';
  int count;

  /// How many of the songs in hand it holds.
  int held;

  /// Its own picture, else the stored cover of its first song.
  final String? custom;
  final String? first;

  /// The song that gives a playlist its cover by going in first.
  Track? firstSong;

  /// Whether it was made just now, so its cover comes out of the colour it
  /// was named on.
  bool fresh;
  final bool initiallyChecked;
  late final place = GlobalKey();

  // A library may have hundreds of playlists. Only build the cards and
  // their springs when the grid, list or keyboard first needs this pocket.
  List<Track> _newest;
  PocketMotion? _motion;
  PocketMotion get motion {
    if (_motion case final known?) return known;
    final made = PocketMotion(_newest);
    if (initiallyChecked) made.check.jump(1);
    return _motion = made;
  }

  void follow(List<Track> newest) {
    _newest = newest;
    _motion?.follow(newest);
  }

  /// Songs under way. A tap waits for them.
  bool busy = false;

  /// What a tap took out, so another puts it back in its place.
  TakenPlaylistTracks? taken;
}

/// Counts and covers change while the pockets keep their places. A search
/// or a new playlist changes the order shared by the grid, list and keyboard.
class _PocketOrder {
  _PocketOrder(this.all, this.query);

  final List<_Pocket> all;
  final String query;
  late final shown = _filter();

  /// New playlist comes first, or after the results of a search.
  late final List<_Pocket?> places = query.isEmpty
      ? [null, ...shown]
      : [...shown, null];

  late final _indices = {
    for (final (index, pocket) in places.indexed) (pocket?.id ?? _newId): index,
  };

  int? indexOf(Key key) => _indices[(key as ValueKey).value];

  /// A word beginning with the query comes before a match inside a word.
  List<_Pocket> _filter() {
    if (query.isEmpty) return all;
    final (starts, holds) = (<_Pocket>[], <_Pocket>[]);
    final start = ' $query';
    for (final pocket in all) {
      if (pocket.searchName.contains(start)) {
        starts.add(pocket);
      } else if (pocket.searchName.contains(query)) {
        holds.add(pocket);
      }
    }
    return starts..addAll(holds);
  }
}

/// "Add to playlist" in the Material style: every playlist is a pocket. A tap
/// puts the songs in at once, another takes them out again.
class PlaylistPocketSheet extends ConsumerStatefulWidget {
  const PlaylistPocketSheet({
    super.key,
    required this.tracks,
    this.namePrefill,
    this.preserveOccurrences = false,
    this.naming = false,
  });

  final List<Track> tracks;

  /// The name a new playlist starts with.
  final String? namePrefill;
  final bool preserveOccurrences;

  /// Opens at the making of a playlist and closes once it is made.
  final bool naming;

  @override
  ConsumerState<PlaylistPocketSheet> createState() =>
      _PlaylistPocketSheetState();
}

class _PlaylistPocketSheetState extends ConsumerState<PlaylistPocketSheet>
    with SingleTickerProviderStateMixin {
  late final _request = PlaylistPickerSummaryRequest.fromTracks(
    widget.tracks,
    preserveOccurrences: widget.preserveOccurrences,
  );
  // A large selection is shared by every pocket tapped. Keep the position
  // of the first song for each key, including imported occurrences.
  late final _positions = _songPositions();
  int get _total => _positions.length;

  Map<String, int> _songPositions() {
    final keys = widget.preserveOccurrences
        ? playlistImportKeys(widget.tracks)
        : widget.tracks.map(trackCollectionKey);
    final positions = <String, int>{};
    for (final (index, key) in keys.indexed) {
      positions[key] ??= index;
    }
    return positions;
  }

  final _flights = GlobalKey<PocketFlightsState>();
  final _hand = GlobalKey();
  final _handGives = ValueNotifier(0);
  final _timers = <Timer>{};

  ProviderSubscription<AsyncValue<List<PlaylistPickerSummary>>>? _summaries;
  ProviderSubscription<AsyncValue<Map<String, PlaylistPocketSongs>>>? _songs;

  /// Null until the playlists are read; the last used comes first.
  List<_Pocket>? _pockets;
  bool _failed = false;

  /// Why the last write failed. It shows in the sheet, as a page snack bar
  /// would be painted behind it.
  String? _notice;

  final _query = TextEditingController();
  String _text = '';
  _PocketOrder? _order;
  late final _finding = FocusNode(onKeyEvent: _key);
  bool _searching = false;

  /// The body keeps its height while a search shortens it.
  double? _kept;
  final _body = GlobalKey();

  /// The row the arrow keys are on.
  int? _cursor;

  late bool _naming = widget.naming;
  bool _creating = false;
  var _new = PocketMotion();
  final _newPlace = GlobalKey();
  int _newCount = 0;

  /// Where the pocket that opened or closed the naming was, and which one
  /// grows from there.
  Rect? _grewFrom;
  String? _grows;
  final _fade = GlobalKey<PocketBodyFadeState>();

  /// Brings the other pockets back once a playlist has its name.
  late final _back = AnimationController(
    vsync: this,
    duration: MotionPace.duration(const Duration(milliseconds: 420)),
    value: 1,
  );

  SheetPageScope? _scope;

  @override
  void initState() {
    super.initState();
    _query.addListener(_queried);
    _summaries = ref.listenManual(
      libraryPlaylistPickerSummariesProvider(_request),
      (_, _) => _arrived(),
    );
    _songs = ref.listenManual(
      playlistPocketSongsProvider,
      (_, _) => _arrived(),
    );
    _arrived(building: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = SheetPageScope.innerOf(context)?..pages.stepsBack = _stepBack;
    if (_back.isAnimating &&
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _back.value = 1;
    }
  }

  /// Back from a name or a search is back to the pockets.
  bool _stepBack() {
    if (!mounted || !_steps) return false;
    if (_creating) return true;
    _naming ? _stopNaming() : _closeSearch();
    return true;
  }

  bool get _steps => (_naming && !widget.naming) || _searching;

  @override
  void dispose() {
    final pages = _scope?.pages;
    if (pages?.stepsBack == _stepBack) pages?.stepsBack = null;
    for (final timer in _timers) {
      timer.cancel();
    }
    _summaries?.close();
    _songs?.close();
    _back.dispose();
    _query.dispose();
    _finding.dispose();
    _handGives.dispose();
    super.dispose();
  }

  void _after(int milliseconds, VoidCallback run) {
    late final Timer timer;
    timer = Timer(
      MaterialMotionScope.allows(context, MaterialMotionTier.mid)
          ? MotionPace.duration(Duration(milliseconds: milliseconds))
          : Duration.zero,
      () {
        _timers.remove(timer);
        if (mounted) run();
      },
    );
    _timers.add(timer);
  }

  void _arrived({bool building = false}) {
    final summaries = _summaries!.read();
    final songs = _songs!.read();
    final pockets = _pockets;
    if (pockets != null) {
      // Later answers only tell which covers stand out now.
      final newest = songs.value;
      if (newest == null || songs.isLoading) return;
      for (final pocket in pockets) {
        if (!pocket.busy) {
          pocket.follow(newest[pocket.id]?.newest ?? const []);
        }
      }
      return;
    }
    void apply(VoidCallback change) =>
        building || !mounted ? change() : setState(change);
    if (summaries.hasError && !summaries.isLoading) {
      apply(() => _failed = true);
      return;
    }
    final rows = summaries.value;
    if (rows == null || (songs.isLoading && !songs.hasValue)) return;
    final newest = songs.value ?? const <String, PlaylistPocketSongs>{};
    final order = lastUsedFirst(
      rows,
      (row) => newest[row.id]?.lastAdded ?? row.createdAt,
    );
    apply(() {
      _failed = false;
      _pockets = [
        for (final row in order)
          _Pocket(
            id: row.id,
            name: row.name,
            count: row.trackCount,
            held: row.containsAllRequestedTracks ? _total : row.heldTrackCount,
            custom: row.coverImagePath,
            first: row.previewCover,
            initiallyChecked:
                row.containsAllRequestedTracks || row.heldTrackCount >= _total,
            newest: newest[row.id]?.newest ?? const [],
          ),
      ];
    });
  }

  // The song in hand.

  Rect? _handRect() => globalRectOf(_hand) ?? _scope?.pages.coverRect?.call();

  (Rect?, double) _handAt(int index) {
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.high)) {
      return (null, 0);
    }
    final hand = _handRect();
    if (hand == null) return (null, 0);
    // A hand of several is wider than one cover.
    return PocketHand.place(hand, index, widget.tracks.length);
  }

  void _give() {
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid)) return;
    if (globalRectOf(_hand) != null) {
      _handGives.value++;
    } else {
      _scope?.pages.coverGives.value++;
    }
  }

  void _tapped(_Pocket pocket) {
    if (pocket.busy) return;
    unawaited(HapticFeedback.lightImpact());
    if (pocket.held >= _total) {
      _takeOut(pocket);
    } else {
      _putIn(pocket);
    }
  }

  /// Count every missing song, but keep positions only for the flying covers.
  (int, List<int>) _missing(_Pocket pocket) {
    final playlist = ref
        .read(libraryCollectionsProvider)
        .playlistById(pocket.id);
    final flying = <int>[];
    var count = 0;
    _positions.forEach((key, index) {
      if (playlist?.containsTrackKey(key) ?? false) return;
      if (count < PocketHand.most) flying.add(index);
      count++;
    });
    return (count, flying);
  }

  void _putIn(_Pocket pocket) {
    final (missing, flying) = _missing(pocket);
    if (missing == 0) return;
    final notifier = ref.read(libraryCollectionsProvider.notifier);
    final taken = pocket.taken;
    final write = taken != null && taken.entries.isNotEmpty
        ? notifier.putTracksBackInPlaylist(pocket.id, taken)
        : notifier.addTracksToPlaylist(
            pocket.id,
            widget.tracks,
            preserveOccurrences: widget.preserveOccurrences,
          );
    final before = (count: pocket.count, held: pocket.held);
    final put = taken?.count ?? missing;
    var failed = false;
    final saved = write.then<void>(
      (_) => pocket.taken = null,
      onError: (Object error, StackTrace stack) {
        _log.e('Failed to add songs to a playlist', error, stack);
        failed = true;
        if (!mounted) return;
        setState(() {
          pocket
            ..count = before.count
            ..held = before.held;
          _notice = context.friendlyError(error);
        });
        pocket.motion.check.target = 0;
        pocket.motion.follow(
          _songs?.read().value?[pocket.id]?.newest ?? const [],
        );
        pocket.motion.setOpen(false);
      },
    );
    setState(() {
      pocket.busy = true;
      _notice = null;
    });
    pocket.motion.setOpen(true);
    _give();
    for (final (order, index) in flying.indexed) {
      final (from, turn) = _handAt(index);
      _flights.currentState?.intoPocket(
        widget.tracks[index],
        from: from,
        turn: turn,
        to: () => globalRectOf(pocket.place),
        motion: pocket.motion,
        wait: order * .085,
        onLanded: () {
          if (!mounted) return;
          final last = order == flying.length - 1;
          if (failed) {
            if (last) _close(pocket, saved, checked: false);
            return;
          }
          setState(() {
            if (pocket.count == 0) pocket.firstSong = widget.tracks[index];
            if (last) {
              pocket
                ..count = before.count + put
                ..held = _total;
            } else {
              pocket.count++;
            }
          });
          if (last) _close(pocket, saved, checked: true);
        },
      );
    }
  }

  /// Closes [pocket] on what went in or came out.
  void _close(_Pocket pocket, Future<void> saved, {required bool checked}) {
    pocket.motion.check.target = checked ? 1 : 0;
    pocket.motion.wake();
    _after(130, () {
      pocket.motion
        ..setOpen(false)
        ..jump();
      // The animation can finish before a slow write, especially when it
      // takes no time. A second tap needs the saved playlist and its order.
      unawaited(
        saved.then((_) {
          if (!mounted) return;
          final held = pocket.held >= _total;
          if (held != checked) {
            pocket.motion.check.target = held ? 1 : 0;
            pocket.motion.wake();
          }
          setState(() => pocket.busy = false);
          _arrived();
        }),
      );
    });
  }

  void _takeOut(_Pocket pocket) {
    final before = (count: pocket.count, held: pocket.held);
    setState(() {
      pocket.busy = true;
      _notice = null;
    });
    pocket.motion.check.target = 0;
    pocket.motion.setOpen(true);
    var kept = false;
    final saved = ref
        .read(libraryCollectionsProvider.notifier)
        .takeTracksOutOfPlaylist(
          pocket.id,
          _positions.keys,
          everyPosition: !widget.preserveOccurrences,
        )
        .then<void>(
          (taken) {
            pocket.taken = taken;
            kept = taken.count == 0;
            if (!mounted || kept) return;
            setState(() {
              pocket
                ..count = math.max(0, before.count - taken.count)
                ..held = 0;
            });
          },
          onError: (Object error, StackTrace stack) {
            _log.e('Failed to take songs out of a playlist', error, stack);
            kept = true;
            if (!mounted) return;
            setState(() => _notice = context.friendlyError(error));
          },
        );
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _close(pocket, saved, checked: false);
      return;
    }
    final songs = widget.tracks.take(PocketHand.most).toList();
    for (final (order, song) in songs.indexed) {
      _after(70 + order * 70, () {
        final card = pocket.motion.raise(song);
        _after(170, () {
          final front = globalRectOf(pocket.place);
          final unit = (front?.width ?? 0) / pocketUnits;
          final rest = PocketMotion.rest(0, pocket.motion.open.value);
          pocket.motion.release(card);
          _flights.currentState?.toHand(
            song,
            from: front == null
                ? null
                : Rect.fromCenter(
                    center: Offset(
                      front.center.dx,
                      front.top +
                          (rest.side / 2 - rest.over + card.dy.value) * unit,
                    ),
                    width: rest.side * unit,
                    height: rest.side * unit,
                  ),
            turn: 1.4,
            to: () => _handAt(order).$1,
            onLanded: () {
              if (mounted) _give();
            },
          );
          if (order == songs.length - 1) _close(pocket, saved, checked: kept);
        });
      });
    }
  }

  // A new playlist.

  void _startNaming() {
    unawaited(HapticFeedback.lightImpact());
    final typed = _query.text.trim();
    _grewFrom = globalRectOf(_newPlace);
    _fade.currentState?.leave(_grewFrom);
    setState(() {
      _grows = _newId;
      _notice = null;
      _new = PocketMotion();
      _newCount = 0;
      _naming = true;
      _kept = null;
    });
    if (typed.isNotEmpty) {
      // The name is written already: what was looked for and not found.
      unawaited(_create(typed));
    }
  }

  void _stopNaming({_Pocket? made}) {
    _grewFrom = globalRectOf(_newPlace);
    _fade.currentState?.leave(_grewFrom);
    if (MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _back.forward(from: 0);
    }
    setState(() {
      _grows = made?.id ?? _newId;
      _naming = false;
      _searching = false;
      if (made != null) _cursor = null;
      _query.clear();
    });
    // A cell that is built again later has nothing left to show of it.
    _after(700, () {
      _grewFrom = null;
      made?.fresh = false;
    });
  }

  Future<void> _create(String name) async {
    if (_creating) return;
    setState(() {
      _creating = true;
      _notice = null;
    });
    final notifier = ref.read(libraryCollectionsProvider.notifier);
    final String id;
    try {
      id = await notifier.createPlaylist(name);
      await notifier.addTracksToPlaylist(
        id,
        widget.tracks,
        preserveOccurrences: widget.preserveOccurrences,
      );
    } catch (error, stack) {
      _log.e('Failed to create a playlist from the picker', error, stack);
      if (!mounted) return;
      setState(() {
        _creating = false;
        _notice = context.friendlyError(error);
      });
      return;
    }
    // A name typed in the search is written before its pocket is on show.
    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final made = _Pocket(
      id: id,
      name: name,
      count: _total,
      held: _total,
      fresh: true,
      motion: _new,
    )..firstSong = widget.tracks.first;
    unawaited(HapticFeedback.lightImpact());
    _new.setOpen(true);
    _give();
    final flying = math.min(PocketHand.most, widget.tracks.length);
    for (var index = 0; index < flying; index++) {
      final (from, turn) = _handAt(index);
      _flights.currentState?.intoPocket(
        widget.tracks[index],
        from: from,
        turn: turn,
        to: () => globalRectOf(_newPlace),
        motion: _new,
        wait: index * .085,
        onLanded: () {
          if (!mounted) return;
          final last = index == flying - 1;
          setState(() => _newCount = last ? _total : _newCount + 1);
          if (!last) return;
          _after(130, () {
            _new
              ..setOpen(false)
              ..jump();
          });
          _after(widget.naming ? 1000 : 620, () => _made(made));
        },
      );
    }
  }

  void _made(_Pocket made) {
    if (widget.naming) {
      unawaited(Navigator.of(context).maybePop());
      return;
    }
    _creating = false;
    _pockets = [made, ...?_pockets];
    _stopNaming(made: made);
    _new = PocketMotion();
    _after(180, () {
      made.motion.check.target = 1;
      made.motion.wake();
    });
  }

  // Finding one.

  void _queried() {
    if (_text == _query.text) return;
    _text = _query.text;
    _order = null;
    setState(() => _cursor = null);
  }

  void _openSearch() {
    final body = _body.currentContext?.size;
    setState(() {
      _searching = true;
      _kept = body?.height;
    });
    _finding.requestFocus();
  }

  void _closeSearch() {
    _finding.unfocus();
    _query.clear();
    setState(() {
      _searching = false;
      _kept = null;
    });
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || !isDesktopPlatform) {
      return KeyEventResult.ignored;
    }
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    final count = _results.shown.length;
    if (count == 0) return KeyEventResult.handled;
    setState(() {
      final cursor = _cursor;
      _cursor = cursor == null
          ? (step > 0 ? 0 : count - 1)
          : (cursor + step) % count;
    });
    _reveal(_cursor!);
    return KeyEventResult.handled;
  }

  void _entered() {
    final shown = _results.shown;
    final cursor = _cursor;
    final query = _query.text.trim();
    if (cursor == null && query.isEmpty) return;
    final at = shown.elementAtOrNull(cursor ?? 0);
    if (at == null) {
      _startNaming();
    } else {
      _tapped(at);
    }
    _finding.requestFocus();
  }

  void _reveal(int index) {
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return;
    final top = (index + (_query.text.trim().isEmpty ? 1 : 0)) * _rowHeight;
    final position = scroll.position;
    final target = top < position.pixels
        ? top
        : top + _rowHeight > position.pixels + position.viewportDimension
        ? top + _rowHeight - position.viewportDimension
        : position.pixels;
    position.jumpTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  _PocketOrder get _results {
    final all = _pockets ?? const <_Pocket>[];
    final order = _order;
    if (order != null && identical(order.all, all)) return order;
    return _order = _PocketOrder(all, _text.trim().toLowerCase());
  }

  // Drawing it.

  static const double _rowHeight = 56;
  ScrollController? _scroll;

  @override
  Widget build(BuildContext context) {
    final tracks = widget.tracks;
    final page = PocketFlights(
      key: _flights,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: AppScrollableSheet(
          initialSize: 0.88,
          builder: (context, controller) {
            _scroll = controller;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppSheetHandle(),
                _header(context),
                Flexible(
                  child: _eased(
                    context,
                    PocketBodyFade(
                      key: _fade,
                      child: _naming
                          ? _form(context, controller)
                          : ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: _kept ?? 0,
                              ),
                              child: KeyedSubtree(
                                key: _body,
                                child: isDesktopPlatform
                                    ? _list(context, controller)
                                    : _grid(context, controller),
                              ),
                            ),
                    ),
                  ),
                ),
                // A visible PocketHand already decodes these for the flight.
                if (!_showsHand(context) &&
                    MaterialMotionScope.allows(
                      context,
                      MaterialMotionTier.high,
                    ))
                  Offstage(
                    child: Row(
                      children: [
                        for (final track in tracks.take(PocketHand.most))
                          SizedBox.square(
                            dimension: 1,
                            child: PocketSongCover(
                              song: track,
                              side: flyingCoverSide,
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
    // A menu turns its pages back itself, and gives them the colours of the
    // song.
    if (_scope != null) return page;
    final steps = PopScope(
      canPop: !_steps,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _stepBack();
      },
      child: page,
    );
    if (tracks.length > 1) return steps;
    return PlayerArtworkTheme(
      artUri: LocalLibraryCoverRequest.of(tracks.first).cover,
      child: steps,
    );
  }

  /// A sheet follows its content down at once, so the content eases. The
  /// other forms ease by themselves.
  Widget _eased(BuildContext context, Widget body) {
    final motion = AppMotion.surface(context);
    if (motion.duration == Duration.zero ||
        SheetPageFrame.of(context) != SheetPageForm.sheet) {
      return body;
    }
    return AnimatedSize(
      alignment: Alignment.topCenter,
      clipBehavior: Clip.none,
      // Up it grows by itself.
      duration: _naming ? motion.duration : const Duration(milliseconds: 1),
      curve: motion.curve,
      child: body,
    );
  }

  bool _showsHand(BuildContext context) =>
      SheetPageFrame.of(context) != SheetPageForm.panel &&
      (_scope?.endInset ?? 0) == 0;

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final scope = _scope;
    final tracks = widget.tracks;
    final l10n = context.l10n;
    final panel = SheetPageFrame.of(context) == SheetPageForm.panel;
    final title = _naming
        ? l10n.playlistPocketNew
        : l10n.collectionAddToPlaylist;
    final back = scope?.pages.back ?? _stepBack;
    if (panel) {
      return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(6, 0, 10, 6),
        child: Row(
          children: [
            _BackButton(small: true, onPressed: back),
            const SizedBox(width: 6),
            Expanded(
              child: _naming
                  ? Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  : _finder(context),
            ),
          ],
        ),
      );
    }
    final inner = scope != null || (_naming && !widget.naming);
    // Two covers in one place: the menu's own stays, ours is not drawn.
    final hand = scope == null || scope.endInset == 0;
    final searches =
        !isDesktopPlatform && !_naming && (_pockets?.length ?? 0) > 6;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SheetPageHeader.height),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              inner || _searching ? tokens.gapLg : tokens.gapXl,
              0,
              (hand ? tokens.gapXl : tokens.gapLg + scope.endInset),
              tokens.gapMd,
            ),
            child: Row(
              children: [
                _BackRoom(
                  shown: inner,
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(end: tokens.gapMd),
                    child: _BackButton(onPressed: back),
                  ),
                ),
                Expanded(
                  child: _searching && !_naming
                      ? _finder(context)
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            StepSwap(
                              value: _naming,
                              step: _naming ? 1 : -1,
                              child: Text(
                                title,
                                style: theme.textTheme.titleLarge,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              tracks.length == 1
                                  ? tracks.first.name
                                  : l10n.tracksCount(tracks.length),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                ),
                if (searches && !_searching) ...[
                  SizedBox(width: tokens.gapSm),
                  IconButton.filled(
                    key: const ValueKey('playlist-pockets-find'),
                    style: IconButton.styleFrom(
                      backgroundColor: theme.colorScheme.surfaceContainerHigh,
                      foregroundColor: theme.colorScheme.onSurface,
                    ),
                    tooltip: l10n.playlistPocketFind,
                    onPressed: _openSearch,
                    icon: const AppIcon(Icons.search_rounded),
                  ),
                ],
                if (hand) ...[
                  SizedBox(width: tokens.gapMd),
                  PocketHand(key: _hand, songs: tracks, gives: _handGives),
                ],
              ],
            ),
          ),
        ),
        if (isDesktopPlatform && !_naming)
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.gapLg,
              0,
              tokens.gapLg,
              tokens.gapSm,
            ),
            child: _finder(context),
          ),
      ],
    );
  }

  Widget _finder(BuildContext context) => AppSearchField(
    key: const ValueKey('playlist-pockets-field'),
    controller: _query,
    focusNode: _finding,
    autofocus: isDesktopPlatform,
    compact: isDesktopPlatform,
    samplesBackdrop: false,
    hintText: isDesktopPlatform
        ? context.l10n.playlistPocketFindOrName
        : context.l10n.playlistPocketFind,
    clearTooltip: MaterialLocalizations.of(context).clearButtonTooltip,
    onClear: isDesktopPlatform ? _query.clear : _closeSearch,
    suffixIcon: isDesktopPlatform
        ? null
        : IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: _closeSearch,
            icon: const AppIcon(Icons.close_rounded),
          ),
    onSubmitted: (_) => _entered(),
  );

  Widget _form(BuildContext context, ScrollController controller) {
    final ideas = playlistNameIdeas(
      context,
      songs: widget.tracks,
      given: widget.namePrefill,
      taken: [for (final pocket in _pockets ?? const <_Pocket>[]) pocket.name],
    );
    final typed = _query.text.trim();
    return NewPlaylistForm(
      motion: _new,
      pocketKey: _newPlace,
      count: _newCount,
      ideas: ideas,
      name: typed.isEmpty ? null : typed,
      busy: false,
      notice: _notice,
      onCreate: _create,
      growsFrom: _grows == _newId ? _grewFrom : null,
      scroll: controller,
    );
  }

  Color _ground(BuildContext context) =>
      ControlSurface.maybeOf(context)?.color ??
      Theme.of(context).bottomSheetTheme.backgroundColor ??
      Theme.of(context).colorScheme.surfaceContainerLow;

  /// What stands under the pockets where there are none, or no answer.
  Widget? _message(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final notice = _notice;
    final text =
        notice ??
        (_failed
            ? l10n.collectionPlaylistsLoadFailed
            : (_pockets?.isEmpty ?? false)
            ? l10n.collectionNoPlaylistsYet
            : null);
    if (text == null) return null;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.tokens.gapXs,
        vertical: context.tokens.gapSm,
      ),
      child: Semantics(
        liveRegion: notice != null,
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: notice != null || _failed
                ? theme.colorScheme.error
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _grid(BuildContext context, ScrollController controller) {
    final tokens = context.tokens;
    final order = _results;
    final places = order.places;
    final message = _message(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - tokens.gapLg * 2;
        final columns = math.max(3, ((width + 16) / 130).floor());
        final gap = columns > 3 ? 18.0 : 14.0;
        final side = (width - gap * (columns - 1)) / columns;
        final text = MediaQuery.textScalerOf(context);
        final theme = Theme.of(context).textTheme;
        double line(TextStyle? style) =>
            text.scale(style?.fontSize ?? 14) * (style?.height ?? 1.43);
        final height =
            side * (1 + (PocketMotion.peek + 6) / pocketUnits) +
            tokens.gapSm +
            line(theme.bodyMedium).ceil() +
            line(theme.bodySmall).ceil() +
            1;
        const between = 8.0;
        return ClipRect(
          clipper: PocketTopClipper(controller),
          child: CustomScrollView(
            controller: controller,
            shrinkWrap: true,
            clipBehavior: Clip.none,
            slivers: [
              if (message != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: tokens.gapLg),
                    child: message,
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  tokens.gapLg,
                  0,
                  tokens.gapLg,
                  tokens.gapLg + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: gap,
                    mainAxisSpacing: between,
                    mainAxisExtent: height,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _Glide(
                      key: ValueKey(places[index]?.id ?? _newId),
                      index: index,
                      columns: columns,
                      stride: Size(side + gap, height + between),
                      child: _cell(context, places[index], side, index),
                    ),
                    childCount: places.length,
                    findChildIndexCallback: order.indexOf,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Lets [child] come back with the other pockets, one after another; the
  /// one that never left has no [index].
  Widget _coming(int? index, Widget child) {
    final start = math.min(index ?? 0, 9) * .05;
    return FadeTransition(
      opacity: index == null
          ? kAlwaysCompleteAnimation
          : _back.drive(
              CurveTween(
                curve: Interval(start, start + .5, curve: Curves.easeOut),
              ),
            ),
      child: child,
    );
  }

  bool _grown(_Pocket? pocket) =>
      _grewFrom != null && _grows == (pocket?.id ?? _newId);

  Widget _cell(BuildContext context, _Pocket? pocket, double side, int index) {
    final theme = Theme.of(context);
    final (title, detail) = _texts(context, pocket);
    final grown = _grown(pocket);
    final drawn = _drawn(context, pocket, side);
    return _Pressed(
      motion: pocket?.motion ?? _new,
      label: _label(title, pocket, detail),
      checked: pocket == null ? null : pocket.held >= _total,
      onTap: pocket == null ? _startNaming : () => _tapped(pocket),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: side * (PocketMotion.peek + 6) / pocketUnits),
          SizedBox.square(
            dimension: side,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(child: _coming(grown ? null : index, drawn)),
                if (pocket != null)
                  PositionedDirectional(
                    end: 2,
                    bottom: 2,
                    child: _coming(
                      grown ? null : index,
                      PocketCheck(
                        motion: pocket.motion,
                        ground: _ground(context),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(height: context.tokens.gapSm),
          _coming(
            // The name waits for its pocket.
            grown ? 9 : index,
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  _detail(context, pocket, detail),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, ScrollController controller) {
    final tokens = context.tokens;
    final order = _results;
    final places = order.places;
    final message = _message(context);
    final cursor = _cursor;
    final over = order.query.isEmpty ? 1 : 0;
    // The first find is what Enter takes.
    final marked = cursor != null
        ? cursor + over
        : order.query.isEmpty
        ? null
        : 0;
    return CustomScrollView(
      controller: controller,
      shrinkWrap: true,
      slivers: [
        if (message != null)
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: tokens.gapLg),
            sliver: SliverToBoxAdapter(child: message),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            tokens.gapSm,
            0,
            tokens.gapSm,
            tokens.gapSm,
          ),
          sliver: SliverFixedExtentList(
            itemExtent: _rowHeight,
            delegate: SliverChildBuilderDelegate(
              (context, index) => _Glide(
                key: ValueKey(places[index]?.id ?? _newId),
                index: index,
                columns: 1,
                stride: const Size(0, _rowHeight),
                child: _row(
                  context,
                  places[index],
                  index,
                  marked: index == marked,
                ),
              ),
              childCount: places.length,
              findChildIndexCallback: order.indexOf,
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    _Pocket? pocket,
    int index, {
    required bool marked,
  }) {
    final theme = Theme.of(context);
    final (title, detail) = _texts(context, pocket);
    final grown = _grown(pocket);
    return _Pressed(
      motion: pocket?.motion ?? _new,
      label: _label(title, pocket, detail),
      checked: pocket == null ? null : pocket.held >= _total,
      onTap: pocket == null ? _startNaming : () => _tapped(pocket),
      row: true,
      marked: marked,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(8, 12, 10, 4),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 40,
              child: _coming(grown ? null : index, _drawn(context, pocket, 40)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _coming(
                grown ? 9 : index,
                Transform.translate(
                  offset: const Offset(0, -2),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (detail.isNotEmpty) _detail(context, pocket, detail),
                    ],
                  ),
                ),
              ),
            ),
            if (pocket != null)
              Transform.translate(
                offset: const Offset(0, -2),
                child: _coming(
                  grown ? null : index,
                  PocketCheck(
                    motion: pocket.motion,
                    ground: Colors.transparent,
                    size: 24,
                    ring: 0,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  (String, String) _texts(BuildContext context, _Pocket? pocket) {
    final l10n = context.l10n;
    if (pocket == null) {
      final typed = _query.text.trim();
      return typed.isEmpty
          ? (l10n.playlistPocketNew, '')
          : (typed, l10n.playlistPocketNew);
    }
    return (
      pocket.name,
      pocket.held > 0 && pocket.held < _total && !pocket.busy
          ? l10n.playlistPocketHeld(pocket.held, _total)
          : l10n.collectionPlaylistTracks(pocket.count),
    );
  }

  String _label(String title, _Pocket? pocket, String detail) =>
      detail.isEmpty ? title : '$title, $detail';

  Widget _detail(BuildContext context, _Pocket? pocket, String detail) {
    final theme = Theme.of(context);
    return RollingCount(
      value: pocket?.count ?? 0,
      text: detail,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _drawn(BuildContext context, _Pocket? pocket, double side) {
    final view = PlaylistPocket(
      key: pocket?.place ?? _newPlace,
      motion: pocket?.motion ?? _new,
      front: pocket == null
          ? NewPocketFront(side: side)
          : _front(context, pocket, side),
    );
    return GrowsFrom(from: _grown(pocket) ? _grewFrom : null, child: view);
  }

  Widget _front(BuildContext context, _Pocket pocket, double side) {
    final colors = Theme.of(context).colorScheme;
    final animate = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    final custom = (pocket.custom ?? '').isNotEmpty;
    final empty = pocket.count == 0 && !custom;
    final song = custom || (pocket.first ?? '').isNotEmpty || empty
        ? null
        : pocket.firstSong;
    return Stack(
      fit: StackFit.expand,
      children: [
        // The first song of an empty playlist gives it its cover.
        AnimatedSwitcher(
          duration: animate
              ? MotionPace.duration(const Duration(milliseconds: 260))
              : Duration.zero,
          layoutBuilder: (current, previous) =>
              Stack(fit: StackFit.expand, children: [...previous, ?current]),
          child: song == null
              ? KeyedSubtree(
                  key: ValueKey(empty),
                  child: _PocketFront(pocket: pocket, side: side),
                )
              : PocketSongCover(
                  key: const ValueKey('first'),
                  song: song,
                  side: side,
                ),
        ),
        if (pocket.fresh && animate)
          IgnorePointer(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 1, end: 0),
              duration: MotionPace.duration(const Duration(milliseconds: 420)),
              builder: (_, left, _) => left == 0
                  ? const SizedBox.shrink()
                  : ColoredBox(color: colors.primary.withValues(alpha: left)),
            ),
          ),
      ],
    );
  }
}

/// The front of a playlist's pocket: its own picture, else its first song's
/// cover where this device can load it.
class _PocketFront extends ConsumerWidget {
  const _PocketFront({required this.pocket, required this.side});

  final _Pocket pocket;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final pixels = pocketCoverPixels(context, side);
    Widget empty(BuildContext _) => ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: AppIcon(
          Icons.queue_music,
          size: math.min(40, side / 2.4),
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    final custom = pocket.custom;
    if (custom != null && custom.isNotEmpty) {
      return Image.file(
        File(custom),
        fit: BoxFit.cover,
        cacheWidth: pixels,
        filterQuality: FilterQuality.low,
        errorBuilder: (context, _, _) => empty(context),
      );
    }
    if (pocket.count == 0) return empty(context);
    final first = pocket.first;
    final cover = collectionCoverIsPortable(first)
        ? first
        : ref
              .watch(
                playlistCoverProvider((
                  id: pocket.id,
                  cover: first,
                  updatedAt: null,
                )),
              )
              .maybeWhen(data: (cover) => cover, orElse: () => first);
    if (cover == null || cover.isEmpty) return empty(context);
    return LocalOrNetworkCoverImage(
      url: cover,
      localCacheWidth: pixels,
      networkCacheWidth: pixels,
      fadeInDuration: Duration.zero,
      placeholder: empty,
    );
  }
}

/// Makes room for the back button beside the title while it is [shown].
class _BackRoom extends StatelessWidget {
  const _BackRoom({required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: shown ? 1 : 0),
      duration: motion.duration,
      curve: motion.curve,
      child: child,
      builder: (_, room, child) => room <= 0
          ? const SizedBox.shrink()
          : room == 1
          ? child!
          : ClipRect(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                widthFactor: room,
                child: Opacity(opacity: room.clamp(0, 1), child: child),
              ),
            ),
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({this.small = false, required this.onPressed});

  final bool small;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tooltip = MaterialLocalizations.of(context).backButtonTooltip;
    if (small) {
      return IconButton(
        style: IconButton.styleFrom(
          fixedSize: const Size.square(32),
          minimumSize: const Size.square(32),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: colors.onSurfaceVariant,
        ),
        tooltip: tooltip,
        onPressed: onPressed,
        icon: const AppIcon(Icons.arrow_back_rounded, size: 18),
      );
    }
    return IconButton.filled(
      style: IconButton.styleFrom(
        backgroundColor: colors.surfaceContainerHigh,
        foregroundColor: colors.onSurface,
      ),
      tooltip: tooltip,
      onPressed: onPressed,
      icon: const AppIcon(Icons.arrow_back_rounded),
    );
  }
}

/// Slides a cell of a grid to its new place when its [index] changes.
class _Glide extends StatefulWidget {
  const _Glide({
    super.key,
    required this.index,
    required this.columns,
    required this.stride,
    required this.child,
  });

  final int index;
  final int columns;
  final Size stride;
  final Widget child;

  @override
  State<_Glide> createState() => _GlideState();
}

class _GlideState extends State<_Glide> with SingleTickerProviderStateMixin {
  late final _way = AnimationController(vsync: this, value: 1);
  Offset _from = Offset.zero;
  Curve _curve = Curves.linear;

  Offset _at(_Glide cell) => Offset(
    cell.index % cell.columns * cell.stride.width,
    cell.index ~/ cell.columns * cell.stride.height,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_way.isAnimating &&
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _way.value = 1;
    }
  }

  @override
  void didUpdateWidget(_Glide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    if (motion.duration == Duration.zero ||
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _way.value = 1;
      return;
    }
    final left = 1 - _curve.transform(_way.value);
    _from = _at(oldWidget) + _from * left - _at(widget);
    if (Directionality.of(context) == TextDirection.rtl) {
      _from = Offset(-_from.dx, _from.dy);
    }
    _curve = motion.curve;
    _way
      ..duration = motion.duration
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _way.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _way,
    builder: (_, child) => Transform.translate(
      offset: _from * (1 - _curve.transform(_way.value)),
      child: child,
    ),
    child: widget.child,
  );
}

/// A pocket to press: the pocket itself gives, its name stays.
class _Pressed extends StatelessWidget {
  const _Pressed({
    required this.motion,
    required this.label,
    required this.checked,
    required this.onTap,
    this.row = false,
    this.marked = false,
    required this.child,
  });

  final PocketMotion motion;
  final String label;

  /// Whether the playlist holds the songs, null for New playlist.
  final bool? checked;
  final VoidCallback onTap;

  /// A row lights up under the pointer and while it is [marked].
  final bool row;
  final bool marked;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      checked: checked,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          onHighlightChanged: (pressed) {
            motion.press.target = pressed ? .95 : 1;
            motion.wake();
          },
          canRequestFocus: !row,
          borderRadius: BorderRadius.circular(row ? 14 : 20),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: row
              ? colors.onSurface.withValues(alpha: .08)
              : Colors.transparent,
          child: Ink(
            decoration: marked
                ? BoxDecoration(
                    color: colors.onSurface.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(14),
                  )
                : null,
            child: child,
          ),
        ),
      ),
    );
  }
}
