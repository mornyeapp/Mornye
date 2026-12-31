import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding, Ticker;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind/artist_pages.dart';
import 'package:mornye/screens/listening_rewind/calendar_pages.dart';
import 'package:mornye/screens/listening_rewind/closing_page.dart';
import 'package:mornye/screens/listening_rewind/opening_pages.dart';
import 'package:mornye/screens/listening_rewind/rewind_chrome.dart';
import 'package:mornye/screens/listening_rewind/rewind_page.dart';
import 'package:mornye/screens/listening_rewind/rewind_route.dart';
import 'package:mornye/screens/listening_rewind/rewind_share.dart';
import 'package:mornye/screens/listening_rewind/song_pages.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/rewind_music.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/widget_capture.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show DesktopTitleBarColor;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';
import 'package:mornye/widgets/played_songs_actions.dart';

String listeningRewindPeriodLabel(
  BuildContext context,
  ListeningRewindPeriod period,
) => switch (period) {
  ListeningRewindPeriod.weeks => context.l10n.listeningRewindLastWeeks(4),
  ListeningRewindPeriod.quarter => context.l10n.listeningRewindLastMonths(3),
  ListeningRewindPeriod.halfYear => context.l10n.listeningRewindLastMonths(6),
  ListeningRewindPeriod.year => context.l10n.listeningRewindThisYear(
    DateTime.now().year,
  ),
};

/// The pages [rewind] has something to tell on, after the first one.
List<RewindPage> _pagesFor(RewindTale tale) {
  final rewind = tale.rewind;
  final year = rewind.year;
  return [
    if (year?.firstPlay != null) FirstSongPage(tale),
    MinutesPage(tale),
    if (year != null && rewind.monthlyMilliseconds.length >= 2)
      MonthsPage(tale),
    if (rewind.newArtists.isNotEmpty) DiscoveriesPage(tale),
    if (rewind.topArtists.length >= 3) ArtistsPage(tale),
    if (rewind.topArtists.isNotEmpty) TopArtistPage(tale),
    if (year != null && year.loyalArtistDays > 1) LoyalPage(tale),
    if (rewind.summary.tracks.length >= 3) SongsPage(tale),
    if (rewind.summary.tracks.isNotEmpty) TopSongPage(tale),
    if (rewind.replay != null) ReplayPage(tale),
    if (rewind.topAlbums.isNotEmpty) AlbumPage(tale),
    if (rewind.favoriteWeekday != null) WeekPage(tale),
    ClosingPage(tale),
  ];
}

/// The story of one period. A page goes on by itself unless the system asks
/// for reduced motion; tapping the first third goes back and the rest on,
/// holding stops the time and dragging turns the page by hand.
class ListeningRewindScreen extends ConsumerStatefulWidget {
  const ListeningRewindScreen({super.key, required this.period, this.origin});

  final ListeningRewindPeriod period;

  /// The card it opens out of, whose number is on its first page.
  final RewindOrigin? origin;

  @override
  ConsumerState<ListeningRewindScreen> createState() =>
      _ListeningRewindScreenState();
}

class _ListeningRewindScreenState extends ConsumerState<ListeningRewindScreen>
    with SingleTickerProviderStateMixin {
  /// As many top songs as the listening statistics list.
  static const _topSongs = 20;

  final _stage = RewindStage(RewindCovers());
  final _keys = FocusNode(debugLabel: 'Rewind');
  final _captureKey = GlobalKey();
  final _told = ValueNotifier(0.0);
  final _row = ValueNotifier(1.0);
  final _actionsShown = ValueNotifier(0.0);
  late final RewindMusic _music;
  bool _musicChosen = false;

  /// The songs the pages can play, as the Library is asked for them.
  ShownSongs? _suited;
  Map<String, PlayableMedia>? _found;
  late final Ticker _ticker = createTicker(_tick);
  late final _drift = DecorativeFrameTicker(_tick);
  MaterialMotionTier _tier = MaterialMotionTier.flagship;
  bool _showing = false;
  bool _current = false;

  /// Where the story is between its pages, and the row over it while held.
  final _position = StageSpring(0, stiffness: 150, damping: .9);
  final _rowShown = StageSpring(1, stiffness: 260, damping: .9);

  late final RewindNumber _firstNumber =
      widget.origin?.number ??
      RewindNumber(
        RewindLook.digitsOf(widget.period, DateTime.now()),
        const [],
      );
  late IntroPage _intro;
  var _pages = <RewindPage>[];
  var _times = <double>[];
  ListeningRewind? _rewind;
  (String, bool, TextDirection)? _made;

  Animation<double>? _entrance;

  /// How far the number has come from its card.
  Animation<double>? _coming;
  Duration? _last;
  var _index = 0;
  var _forward = true;
  var _seen = 0;
  var _shownFor = 0.0;
  var _held = false;
  var _bySelf = true;
  var _sharing = false;
  RewindPage? _settling;
  List<int> _rolled = [];
  var _toLoad = const <(String, int)>[];
  var _loaded = 0;

  double? _dragFrom;
  double _dragged = 0;
  int _dragPage = 0;

  bool get _closing => _entrance?.status == AnimationStatus.reverse;

  @override
  void initState() {
    super.initState();
    _music = RewindMusic(ref.read(musicPlayerRuntimeProvider));
    _stage.covers.addListener(_pictureArrived);
  }

  void _pictureArrived() {
    if (_showing && _index == 0 && !_ticker.isActive && !_drift.isActive) {
      _syncClock();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    _tier = context.isMornye
        ? MaterialMotionTier.flagship
        : MaterialMotionScope.of(context, MotionArea.pictures);
    // A screen reader needs its own time for a page.
    _bySelf = !still && !MediaQuery.accessibleNavigationOf(context);
    final theme = Theme.of(context).textTheme;
    _stage
      ..still = still
      ..mornye = context.isMornye
      ..rtl = Directionality.of(context) == TextDirection.rtl
      ..textScale = (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(
        .9,
        1.35,
      )
      ..setFonts(theme.displayLarge!, theme.bodyLarge!);
    final entrance = ModalRoute.of(context)?.animation;
    if (entrance != _entrance) {
      _entrance?.removeStatusListener(_entranceChanged);
      _entrance = entrance?..addStatusListener(_entranceChanged);
    }
    _coming = MaterialMotionRoute.entranceOf(context);
    final made = (
      Localizations.localeOf(context).toString(),
      context.isMornye,
      Directionality.of(context),
    );
    if (made != _made) {
      _made = made;
      _makePages();
    }
    if (still) {
      _stage.advance(0);
      _held = false;
      _rowShown.jump(1);
      _position.jump(_index.toDouble());
      _row.value = 1;
    }
    if (!_bySelf) _told.value = 1;
    _showActions();
  }

  void _entranceChanged(AnimationStatus status) {
    _music.closing = status == AnimationStatus.reverse;
    if (status == AnimationStatus.reverse) {
      _held = false;
      _intro.closing = true;
      _syncClock();
    }
  }

  void _makePages() {
    for (final page in _pages) {
      page.dispose();
    }
    _stage.clearTexts();
    final tale = RewindTale(
      stage: _stage,
      rewind: _rewind,
      period: widget.period,
      l10n: context.l10n,
      locale: Localizations.localeOf(context).toString(),
    );
    _intro = IntroPage(
      tale,
      _pages.isEmpty ? _firstNumber : _intro.number,
      listeningRewindPeriodLabel(context, widget.period),
    );
    _rolled = List.filled(_intro.number.digits.length, -1);
    final story = _rewind != null && !_rewind!.isEmpty;
    _pages = [_intro, if (story) ..._pagesFor(tale)];
    _toLoad = [..._digitCovers, if (story) ...tale.covers];
    _loaded = 0;
    _found = null;
    _suited = !story
        ? null
        : ShownSongs([
            for (final track in {
              for (final page in _pages)
                for (final track in page.music) track.key: track,
            }.values)
              ListeningTotal(track, 0, 0),
          ]);
    final times = _times;
    _times = [
      for (var i = 0; i < _pages.length; i++) i < times.length ? times[i] : 0,
    ];
    _index = math.min(_index, _pages.length - 1);
    _seen = math.min(_seen, _index);
    _position.jump(_index.toDouble());
    _showActions();
  }

  List<(String, int)> get _digitCovers => [
    for (final digit in _intro.number.digits)
      for (final cover in digit.covers.nonNulls) (cover, RewindCovers.digit),
  ];

  @override
  void dispose() {
    _stage.covers.removeListener(_pictureArrived);
    _entrance?.removeStatusListener(_entranceChanged);
    _music.dispose();
    _ticker.dispose();
    _drift.dispose();
    for (final page in _pages) {
      page.dispose();
    }
    _stage.dispose();
    _stage.covers.dispose();
    _keys.dispose();
    _told.dispose();
    _row.dispose();
    _actionsShown.dispose();
    super.dispose();
  }

  bool get _turning =>
      _dragFrom != null ||
      !_position.isResting ||
      _held ||
      _rowShown.target != 1 ||
      !_rowShown.isResting ||
      !(_entrance?.isCompleted ?? true);

  bool get _settled => !_turning && _times[_index] >= _pages[_index].told;

  bool get _stillPicture {
    if (!_settled) return false;
    if (_index == 0) {
      return _intro.number.isResting &&
          !_intro.number.digits.any((digit) => digit.canRoll(_stage.covers));
    }
    return !_tier.atLeast(MaterialMotionTier.high) &&
        (!_bySelf || _index == _pages.length - 1);
  }

  void _syncClock() {
    final stillPicture = _stillPicture;
    final held =
        _held &&
        _rowShown.target == 0 &&
        _rowShown.isResting &&
        _position.isResting;
    final done =
        stillPicture &&
        (!_bySelf || _index == _pages.length - 1) &&
        _loaded >= _toLoad.length;
    if (!_showing || !(_current || _closing) || _stage.still || held || done) {
      _ticker.stop();
      _drift.stop();
      _last = null;
      if (!_stage.still) _stage.frame = 0;
      return;
    }
    // A finger or a page turn always gets the display clock. The progress
    // row can keep time on its own once the page has stopped changing.
    if (stillPicture ||
        !_turning && _tier == MaterialMotionTier.low ||
        _settled && _tier != MaterialMotionTier.flagship) {
      _ticker.stop();
      _drift.start();
    } else if (!_ticker.isActive) {
      _drift.stop();
      _ticker.start();
    }
  }

  void _showActions() {
    if (_pages.length < 2) return;
    final last = _pages.length - 1;
    if (_stage.still) {
      _actionsShown.value = _index == last ? 1 : 0;
      return;
    }
    // They leave with the page, and are gone before it is half turned.
    final near = ((_position.value - last) / .4 + 1).clamp(0.0, 1.0);
    final t = _times.last;
    _actionsShown.value = near == 0
        ? 0
        : near *
              (t >= 2.6
                  ? 1
                  : _stage
                        .rise(t, after: .9, stiffness: 150, damping: .8)
                        .clamp(0.0, 1.2));
  }

  void _tick(Duration _) {
    // Both clocks share the frame time, even when one has just started.
    final elapsed = SchedulerBinding.instance.currentFrameTimeStamp;
    final seconds = _last == null
        ? 1 / 60
        : (elapsed - _last!).inMicroseconds / 1e6;
    _last = elapsed;
    // After a pause the story goes on where it was.
    final step = math.min(seconds, .05);
    final story = _held ? 0.0 : step;
    final paint = !_stillPicture && (!_held || !_position.isResting);
    _row.value = (_rowShown..target = _held ? 0 : 1).step(step).clamp(0.0, 1.0);
    if (_dragFrom == null) _position.step(step);
    _stage.advance(story);
    final near = _position.value.floor();
    _times[_index] += story;
    if (near != _index && near >= 0 && near < _pages.length) {
      _times[near] += story;
    }
    if (!_held) _rollNumber(story);
    final page = _pages[_index];
    final whole = _entrance?.isCompleted ?? true;
    if (_bySelf && !_held && _dragFrom == null && whole && _pages.length > 1) {
      _shownFor += story;
      if (_shownFor >= page.seconds && _index < _pages.length - 1) {
        _go(_index + 1);
      }
    }
    _told.value = !_bySelf || page.seconds.isInfinite
        ? 1
        : _shownFor / page.seconds;
    if (whole && _stage.now > .6 + _loaded * .08) _loadNext();
    _look();
    _showActions();
    if (paint) _stage.repaint();
    _syncClock();
  }

  /// Loads the covers still to come one by one, so a digit and a page find
  /// their picture and a page its hue.
  void _loadNext() {
    if (_loaded >= _toLoad.length) return;
    final (cover, width) = _toLoad[_loaded++];
    _stage.covers.of(cover, width);
    if (width != RewindCovers.digit) _stage.covers.hueOf(cover);
  }

  /// The covers in the digits go on, one digit after the other.
  void _rollNumber(double seconds) {
    if (_index > 0 && _position.isResting && !_closing) return;
    for (final (i, digit) in _intro.number.digits.indexed) {
      digit.growth = 1;
      final turn = ((_times[0] - .9 - i * .12) / 1.5).floor();
      if (turn >= 0 &&
          turn > _rolled[i] &&
          !_closing &&
          digit.rollIfReady(_stage.covers)) {
        _rolled[i] = turn;
      }
    }
    _intro.number.step(seconds);
  }

  /// Rebuilds the row and the window's colours when another page is the one
  /// that shows.
  void _look() {
    final seen = _position.value.round().clamp(0, _pages.length - 1);
    if (seen != _seen) setState(() => _seen = seen);
  }

  void _go(int index) {
    if (index < 0 || index >= _pages.length || index == _index) return;
    _enter(index, shown: (_position.value - index).abs() < .5);
    if (_stage.still) {
      _position.jump(index.toDouble());
      _stage.repaint();
    } else {
      _position.target = index.toDouble();
      _syncClock();
    }
    _look();
  }

  /// [shown] is a page let go before it had turned, which goes on where it
  /// was instead of starting over in view.
  void _enter(int index, {bool shown = false}) {
    final page = _pages[index];
    _forward = index > _index;
    if (!shown) {
      page.enter(index > 0 ? _pages[index - 1] : null);
      // Going back finds a page as it was left.
      _times[index] = _forward ? 0 : page.told;
    }
    _settling = _forward || shown ? null : page;
    _shownFor = 0;
    _told.value = _bySelf ? 0 : 1;
    _music.page = index;
    setState(() => _index = index);
    _showActions();
  }

  void _hold(bool held) {
    if (_stage.still || _closing) return;
    _held = held;
    _syncClock();
  }

  void _dragStart(DragStartDetails details) {
    if (_pages.length < 2) return;
    _hold(false);
    _dragFrom = _position.value;
    _dragPage = _index;
    _dragged = 0;
    _syncClock();
  }

  void _dragUpdate(DragUpdateDetails details) {
    final from = _dragFrom;
    if (from == null) return;
    _dragged += details.primaryDelta! * (_stage.rtl ? 1 : -1);
    final span = math.min(context.size!.width * .8, 520);
    final double to = (from + _dragged / span).clamp(
      math.max(0.0, _dragPage - 1.0),
      math.min(_pages.length - 1.0, _dragPage + 1.0),
    );
    // The page that shows from under the finger starts its own telling.
    final page = to > from ? to.ceil() : to.floor();
    if (page != _index && (to - _index).abs() > .02) _enter(page);
    _position.jump(to);
    if (_stage.still) _stage.repaint();
    _look();
  }

  void _dragEnd(double velocity) {
    final from = _dragFrom;
    if (from == null) return;
    _dragFrom = null;
    final at = _position.value;
    final speed = velocity * (_stage.rtl ? 1 : -1);
    final to = speed.abs() > 300
        ? (speed > 0 ? at.ceil() : at.floor())
        : at.round();
    if (to != _index) {
      _enter(to.clamp(0, _pages.length - 1), shown: to == _dragPage);
    }
    _forward = to >= at;
    if (_stage.still) {
      _position.jump(_index.toDouble());
      _stage.repaint();
    } else {
      _position
        ..target = _index.toDouble()
        ..velocity = (speed / 400).clamp(-8.0, 8.0);
      _syncClock();
    }
    _look();
  }

  /// Left and Right turn the pages, on a keyboard as on a remote; Space
  /// holds the page and Escape closes the story.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final onButton = FocusManager.instance.primaryFocus != _keys;
    if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space && !onButton) {
      if (event is KeyDownEvent) _hold(!_held);
      return KeyEventResult.handled;
    }
    final side = switch (key) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (side == 0) return KeyEventResult.ignored;
    // The last page's buttons sit side by side: reach them all first.
    if (_index == _pages.length - 1 &&
        onButton &&
        event is! KeyUpEvent &&
        (FocusManager.instance.primaryFocus?.focusInDirection(
              side < 0 ? TraversalDirection.left : TraversalDirection.right,
            ) ??
            false)) {
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent) _go(_stage.rtl ? _index - side : _index + side);
    return KeyEventResult.handled;
  }

  void _paint(Canvas canvas, Size size) {
    final brush = RewindBrush(canvas, _stage);
    final last = _pages.length - 1;
    final at = _forward
        ? math.min(_position.value, _index.toDouble())
        : math.max(_position.value, _index.toDouble());
    final position = (_dragFrom == null ? at : _position.value).clamp(
      0.0,
      last.toDouble(),
    );
    final under = position.floor();
    final along = position - under;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(_stage.scale);
    final coming = _coming;
    final opened = coming == null || widget.origin == null ? 1.0 : coming.value;
    _intro.opened = opened;
    // Closing leads back to the number. Once it fills the window, there
    // is no page to see behind it and no fade layer to composite.
    final shown = _closing && under > 0 ? smooth((1 - opened) / .3) : 0.0;
    if (shown == 1) {
      _paintPage(brush, 0, 1);
      canvas.restore();
      return;
    }
    _paintPage(brush, under, 1);
    if (along > .0004 && under < last) {
      final page = _pages[under + 1];
      final before = _pages[under];
      final edges = [
        if (!_stage.mornye)
          for (final (i, color) in page.edges.indexed)
            (
              color,
              page.reveal(
                (along + (i == 0 ? .12 : .06) * math.sin(along * math.pi))
                    .clamp(0.0, 1.0),
                before,
              ),
            ),
      ];
      final window = page.reveal(along, before);
      final there = page.opensFrom(before)
          ? smooth(segment(along, 0, .24))
          : 1.0;
      if (there < 1) {
        canvas.saveLayer(
          (edges.firstOrNull?.$2 ?? window).getBounds().inflate(1),
          Paint()..color = Color.fromRGBO(0, 0, 0, there),
        );
      }
      for (final (color, path) in edges) {
        canvas.drawPath(path, Paint()..color = color);
      }
      canvas
        ..save()
        ..clipPath(window);
      _paintPage(brush, under + 1, along);
      canvas.restore();
      if (there < 1) canvas.restore();
    }
    if (shown > 0) {
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, shown));
      _paintPage(brush, 0, 1);
      canvas.restore();
    }
    canvas.restore();
  }

  void _paintPage(RewindBrush brush, int index, double entered) {
    final page = _pages[index];
    _stage.mornye
        ? brush.backdrop(page.picture, page.page)
        : brush.canvas.drawRect(
            Offset.zero & _stage.size,
            Paint()..color = page.page,
          );
    final frame = _stage.frame;
    if (page == _settling) {
      _stage.frame = double.infinity;
      _settling = null;
    }
    page.paint(
      brush,
      _stage.still ? math.max(_times[index], page.told) : _times[index],
      entered,
    );
    _stage.frame = frame;
  }

  /// Gives every page its song once the Library told which ones it has.
  Future<void> _songsFound(Map<String, PlayableMedia> owned) async {
    _found = owned;
    final on = await ref.read(listeningRewindMusicProvider.future);
    if (!mounted || !identical(owned, _found)) return;

    // Most stories never need a second Library read. If even the opening
    // shortlist runs out, keep looking in listening order, a batch at a time.
    final ranked = _rewind!.summary.tracks;
    final suited = _suited!;
    late final asked = {for (final t in suited.totals) t.track.key};
    late final tried = {for (final song in owned.values) song.source};
    var next = 0;
    Future<Map<String, PlayableMedia>> findMore() async {
      bool current() => mounted && identical(owned, _found);
      while (current() && next < ranked.length) {
        final batch = <ListeningTotal>[];
        while (batch.length < 60 && next < ranked.length) {
          final total = ranked[next++];
          if (!asked.contains(total.track.key)) batch.add(total);
        }
        if (batch.isEmpty) break;
        final lookup = listeningRewindSongsProvider(ShownSongs(batch));
        final reading = ref.listenManual(lookup, (_, _) {});
        try {
          final found = await ref.read(lookup.future);
          if (!current()) break;
          final other = {
            for (final entry in found.entries)
              if (tried.add(entry.value.source)) entry.key: entry.value,
          };
          if (other.isNotEmpty) return other;
        } finally {
          reading.close();
        }
      }
      return const {};
    }

    _music
      ..page = _index
      ..songs = RewindSongs(
        [for (final page in _pages) page.music],
        owned,
        findMore: findMore,
      );
    // The Library tells again when it changes; the choice stays.
    if (_musicChosen) return;
    _musicChosen = true;
    // A screen reader is not talked over unless its listener asks for it.
    _music.on = on && !MediaQuery.accessibleNavigationOf(context);
  }

  void _toggleMusic() {
    final on = !_music.on;
    _music.on = on;
    unawaited(ref.read(listeningRewindMusicProvider.notifier).set(on));
  }

  /// Offers the summary card, with the page on screen as the alternative.
  Future<void> _chooseShare() async {
    final sharePage = await showAppModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) =>
          RewindShareSheet(rewind: _rewind!, period: widget.period),
    );
    if (sharePage == true && mounted) await _share();
  }

  /// Shares the page on screen, without the controls, as an image.
  Future<void> _share() async {
    if (_sharing) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    setState(() => _sharing = true);
    try {
      await _stage.covers.waitForPictures();
      if (!mounted) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final File? file = await captureBoundaryToPngFile(
        _captureKey,
        pixelRatio: pixelRatio,
        fileName: 'mornye_rewind.png',
      );
      if (file == null) throw StateError('Page could not be captured');
      await shareRewindImage(file, text: l10n.listeningRewindIntroTitle);
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.listeningRewindShareError)),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final loaded = ref.watch(listeningRewindProvider(widget.period));
    if (loaded.value case final rewind? when rewind != _rewind) {
      _rewind = rewind;
      _makePages();
    }
    if (widget.origin == null) {
      final covers = ref
          .watch(listeningRewindCoversProvider(widget.period))
          .value;
      if (covers != null &&
          covers.isNotEmpty &&
          _intro.number == _firstNumber) {
        _intro.number = RewindNumber(
          RewindLook.digitsOf(widget.period, DateTime.now()),
          covers,
        );
        _toLoad.insertAll(_loaded, _digitCovers);
      }
    }
    if (_suited case final suited?) {
      // A warm lookup may already have finished before this build.
      final songs = ref.watch(listeningRewindSongsProvider(suited)).value;
      if (songs != null && !identical(_found, songs)) {
        unawaited(_songsFound(songs));
      }
    }
    final page = _pages[_seen];
    final color = page.rowInk;
    final lastPage = _pages.length > 1 && _index == _pages.length - 1;
    final message = loaded.hasError
        ? l10n.listeningRewindLoadError
        : _rewind?.isEmpty ?? false
        ? ref.watch(
                settingsProvider.select((s) => s.listeningStatisticsEnabled),
              )
              ? l10n.listeningRewindEmpty
              : l10n.listeningRewindRecordingOff
        : null;
    _showing = message == null && TickerMode.valuesOf(context).enabled;
    _current = ModalRoute.isCurrentOf(context) != false;
    _syncClock();
    final row = RewindTopRow(
      color: color,
      music: message == null ? _music : null,
      onMusic: _toggleMusic,
      progress: message != null
          ? null
          : RewindProgress(
              count: _pages.length,
              index: _index,
              value: _told,
              color: color,
              thickness: rewindDesktopChrome(context) ? 3 : 4,
            ),
    );
    final Widget body;
    if (message != null) {
      body = Stack(
        children: [
          _RewindMessage(text: message, color: color),
          Positioned(top: 0, left: 0, right: 0, child: row),
        ],
      );
    } else {
      body = _story(context, row: row, color: color, lastPage: lastPage);
    }
    return DesktopTitleBarColor(
      layer: 3,
      ownTitleBarOnly: true,
      color: page.page,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: ThemeData.estimateBrightnessForColor(color) == Brightness.light
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: page.page,
          body: Focus(
            focusNode: _keys,
            autofocus: !isAndroidTv,
            canRequestFocus: !isAndroidTv,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: body,
          ),
        ),
      ),
    );
  }

  Widget _story(
    BuildContext context, {
    required Widget row,
    required Color color,
    required bool lastPage,
  }) {
    final l10n = context.l10n;
    final padding = MediaQuery.viewPaddingOf(context);
    final bar = RewindTopRow.heightOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _stage.layout(
          constraints.biggest,
          // A window with its own title bar has no padding for the row.
          rewindDesktopChrome(context) ? padding.copyWith(top: 0) : padding,
          bar: bar,
          side: isDesktopPlatform ? RewindSideButton.room : 0,
        );
        if (widget.origin case final origin?) {
          _intro.from = [
            for (final (:at, :size) in origin.digits)
              (at: at / _stage.scale, size: size / _stage.scale),
          ];
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              container: true,
              label:
                  '${l10n.listeningRewindSlide(_index + 1, _pages.length)}. '
                  '${_pages[_index].spoken}',
              customSemanticsActions: {
                CustomSemanticsAction(label: l10n.listeningRewindNext): () =>
                    _go(_index + 1),
                CustomSemanticsAction(
                  label: l10n.listeningRewindPrevious,
                ): () =>
                    _go(_index - 1),
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapUp: (details) {
                  final third = constraints.maxWidth / 3;
                  final x = details.localPosition.dx;
                  final back = _stage.rtl ? x > third * 2 : x < third;
                  _go(back ? _index - 1 : _index + 1);
                },
                onLongPressStart: (_) => _hold(true),
                onLongPressEnd: (_) => _hold(false),
                onLongPressCancel: () => _hold(false),
                onHorizontalDragStart: _dragStart,
                onHorizontalDragUpdate: _dragUpdate,
                onHorizontalDragEnd: (details) =>
                    _dragEnd(details.primaryVelocity ?? 0),
                onHorizontalDragCancel: () => _dragEnd(0),
                child: RepaintBoundary(
                  key: _captureKey,
                  child: CustomPaint(
                    painter: RewindPainter(_stage, _paint),
                    size: Size.infinite,
                  ),
                ),
              ),
            ),
            if (lastPage || _pages.length > 1 && _actionsShown.value > 0)
              _actions(context, leaving: !lastPage),
            if (isDesktopPlatform)
              for (final back in const [true, false])
                RewindSideButton(
                  back: back,
                  shown: _pages.length > 1 && (back ? _index > 0 : !lastPage),
                  color: back
                      ? _pages[_index].backInk
                      : _pages[_index].forwardInk,
                  onPressed: () => _go(back ? _index - 1 : _index + 1),
                ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder(
                valueListenable: _row,
                builder: (context, shown, child) =>
                    Opacity(opacity: shown, child: child),
                child: row,
              ),
            ),
          ],
        );
      },
    );
  }

  /// Play, Save and Share under the last page's numbers.
  Widget _actions(BuildContext context, {required bool leaving}) {
    final l10n = context.l10n;
    final closing = _pages.last as ClosingPage;
    final ink = closing.ink;
    final songs = PlayedSongsList.watch(
      ref,
      _rewind!.summary.tracks.take(_topSongs).toList(),
    );
    void save() {
      final period = widget.period == ListeningRewindPeriod.year
          ? '${_rewind!.range.start.year}'
          : listeningRewindPeriodLabel(context, widget.period);
      songs.save(context, '${l10n.listeningRewind} · $period');
    }

    final onShare = _sharing ? null : _chooseShare;
    final desktop = rewindDesktopChrome(context);
    final Widget share;
    if (desktop) {
      share = DesktopPushButton(
        accent: true,
        label: l10n.listeningRewindShare,
        onPressed: onShare,
      );
    } else if (context.isMornye) {
      share = AppActionButton(
        onPressed: onShare,
        icon: const Icon(Icons.share),
        label: Text(l10n.listeningRewindShare),
      );
    } else {
      share = ExpressiveButton(
        onPressed: onShare,
        icon: const Icon(Icons.share),
        style: ButtonStyle(
          backgroundColor: WidgetStatePropertyAll(ink),
          foregroundColor: WidgetStatePropertyAll(closing.page),
          iconColor: WidgetStatePropertyAll(closing.page),
          minimumSize: const WidgetStatePropertyAll(Size.fromHeight(56)),
          textStyle: WidgetStatePropertyAll(
            Theme.of(context).textTheme.titleMedium,
          ),
        ),
        child: Text(l10n.listeningRewindShare),
      );
    }
    final buttons = Row(
      children: desktop
          ? [
              share,
              if (songs.ready) ...[
                const SizedBox(width: 10),
                DesktopPushButton(
                  label: l10n.tooltipPlay,
                  onPressed: songs.playAll,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: DesktopPushButton(
                    label: l10n.homeMixSaveAsPlaylist,
                    onPressed: save,
                  ),
                ),
              ],
            ]
          : [
              if (songs.ready) ...[
                _RewindSongsButton(
                  icon: Icons.play_arrow,
                  tooltip: l10n.tooltipPlay,
                  color: ink,
                  onPressed: songs.playAll,
                ),
                const SizedBox(width: 10),
                _RewindSongsButton(
                  icon: Icons.playlist_add,
                  tooltip: l10n.homeMixSaveAsPlaylist,
                  color: ink,
                  onPressed: save,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(child: share),
            ],
    );
    final height = desktop ? 36.0 : 56.0;
    closing.actions = height / _stage.scale;
    final at = closing.actionsAt;
    final scale = _stage.scale;
    return Positioned(
      left: at.left * scale,
      top: at.top * scale,
      width: at.width * scale,
      height: height,
      child: ValueListenableBuilder(
        valueListenable: _actionsShown,
        builder: (context, come, child) => Opacity(
          opacity: math.min(1, come),
          child: Transform.translate(
            offset: Offset(0, (1 - come) * 40),
            child: child,
          ),
        ),
        child: IgnorePointer(
          ignoring: leaving,
          child: ExcludeFocus(
            excluding: leaving,
            child: ExcludeSemantics(excluding: leaving, child: buttons),
          ),
        ),
      ),
    );
  }
}

class _RewindMessage extends StatelessWidget {
  const _RewindMessage({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: rewindDesktopChrome(context)
                ? textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    height: 1.35,
                    color: color.withValues(alpha: .7),
                  )
                : textTheme.titleMedium?.copyWith(color: color),
          ),
        ),
      ),
    );
  }
}

/// Plays or saves the Rewind's songs, a circle in the page's own ink.
class _RewindSongsButton extends StatelessWidget {
  const _RewindSongsButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AppIconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: AppIcon.adaptive(icon, color: color),
    style: IconButton.styleFrom(
      foregroundColor: color,
      backgroundColor: color.withValues(alpha: .16),
      fixedSize: const Size.square(56),
      shape: const CircleBorder(),
    ),
  );
}
