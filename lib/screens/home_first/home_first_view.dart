import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/home_first/home_first_scope.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';

/// Reduced motion.
const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// Something to listen to, and the page or sheet that offers it.
class HomeFirstAction {
  const HomeFirstAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

enum HomeFirstKind {
  song(Icons.music_note),
  station(Icons.radio),
  episode(Icons.podcasts),
  book(Icons.menu_book);

  const HomeFirstKind(this.icon);

  final IconData icon;
}

/// One thing that can fill a place.
class HomeFirstItem {
  const HomeFirstItem({
    required this.id,
    required this.title,
    this.artist = '',
    String? look,
    this.image,
    this.kind = HomeFirstKind.song,
    this.onTap,
  }) : look = look ?? id;

  final String id;
  final String title;
  final String artist;

  /// Items of one look have the same cover, as an album's songs.
  final String look;
  final ImageProvider? image;
  final HomeFirstKind kind;
  final VoidCallback? onTap;

  HomePlaceArt art(BuildContext context, IconData Function(IconData) icon) =>
      HomePlaceArt(
        id: id,
        label: artist.isEmpty
            ? title
            : context.l10n.homeFirstTitleByArtist(title, artist),
        image: image,
        icon: icon(kind.icon),
      );
}

/// The music folder whose songs fill the places.
class HomeFirstFolder {
  const HomeFirstFolder({
    required this.name,
    required this.songs,
    required this.reading,
    this.progress,
  });

  /// Empty for songs that came without a folder, as from a backup.
  final String name;
  final int songs;

  /// Whether more of its songs may come.
  final bool reading;

  /// In `0..1`, null while its size is not known.
  final double? progress;
}

enum _Mode {
  /// Nothing yet: the places offer what there is to listen to.
  start,

  /// What was played or downloaded takes a place each.
  gathering,

  /// A folder's covers fill the places.
  filling,
}

/// The first Home: nine places that light up for what the app can play, fill
/// with the covers of what comes, and leave for the page's shelves.
class HomeFirstView extends StatefulWidget {
  const HomeFirstView({
    super.key,
    required this.controller,
    required this.glyphOf,
    required this.ways,
    required this.hint,
    required this.lead,
    required this.others,
    required this.shelves,
    required this.spare,
    required this.heard,
    required this.folder,
    required this.emptyFolder,
    required this.onListen,
    required this.covered,
    required this.yields,
  });

  final HomeFirstController controller;

  /// The theme's own glyph for an icon.
  final IconData Function(IconData icon) glyphOf;

  /// What the places offer, in turn.
  final List<HomeFirstAction> ways;

  /// Said under the heading where the offers do not take turns.
  final String hint;
  final HomeFirstAction lead;
  final List<HomeFirstAction> others;

  /// What the shelf cover of each slot shows, null for one without.
  final List<HomeFirstItem?> shelves;

  /// More songs, for slots that look alike.
  final List<HomeFirstItem> spare;

  /// What was played here, oldest first.
  final List<HomeFirstItem> heard;
  final HomeFirstFolder? folder;

  /// The folder that was read without a song in it.
  final String? emptyFolder;

  /// Plays what the Library already has, null when there is nothing to play
  /// or something plays.
  final VoidCallback? onListen;

  /// Whether the last picture of the first run still covers the page.
  final bool covered;

  /// Whether the page below has something that must not stay covered.
  final bool yields;

  @override
  State<HomeFirstView> createState() => _HomeFirstViewState();
}

class _HomeFirstViewState extends State<HomeFirstView>
    with SingleTickerProviderStateMixin {
  final _places = HomePlaces();
  final _screen = GlobalKey();
  final _grid = GlobalKey();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  Timer? _sleep;

  var _mode = _Mode.start;
  bool _started = false;
  bool _wordsIn = false;
  bool _buttonsIn = false;
  bool _listenIn = false;
  bool _leaving = false;

  /// Nothing changes by itself with a screen reader or reduced motion.
  bool _calm = false;

  // The offer that is lit.
  int _way = -1;
  int _walkTurn = 0;

  // What fills the places.
  final _arts = <String, HomePlaceArt>{};
  final _items = <HomePlace, HomeFirstItem>{};
  final _looks = <String>{};
  final _heard = <String>{};

  /// What was played in an earlier session; it does not come from the player.
  final _known = <String>{};
  final _waiting = <HomeFirstItem>[];
  double _wait = 0;
  double _fillAt = 0;
  double _patience = double.infinity;
  double _waited = 0;
  bool _nextDue = false;

  /// Whether the last folder had no songs, until the walk goes on.
  bool _foundNone = false;

  /// What was just played for the first time.
  HomeFirstItem? _first;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _places.still = MediaQuery.disableAnimationsOf(context);
    _calm = _places.still || MediaQuery.accessibleNavigationOf(context);
    widget.controller.places = _places;
    _sync();
  }

  @override
  void didUpdateWidget(HomeFirstView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _sleep?.cancel();
    _ticker.dispose();
    if (widget.controller.places == _places) widget.controller.places = null;
    for (final art in _arts.values) {
      art.dispose();
    }
    _places.dispose();
    super.dispose();
  }

  // ---- time

  void _wake() {
    _sleep?.cancel();
    _sleep = null;
    if (_ticker.isActive) return;
    _last = Duration.zero;
    unawaited(_ticker.start().orCancel.catchError((_) {}));
  }

  void _tick(Duration now) {
    final passed = (now - _last).inMicroseconds / 1e6;
    _last = now;
    _step(math.min(passed, .05) / MotionPace.timeScale);
    if (!mounted) return;
    if (_places.isSettled && _places.sinceSettled! > 1.7) {
      _ticker.stop();
      widget.controller.stage = HomeFirstStage.off;
      return;
    }
    if (_leaving || _places.isMoving) return;
    // Nothing moves until something is due.
    _ticker.stop();
    final next = _places.untilNext;
    if (next == null) return;
    _sleep = Timer(
      Duration(microseconds: (next * MotionPace.timeScale * 1e6).ceil()),
      () {
        _sleep = null;
        _step(next);
        _wake();
      },
    );
  }

  void _step(double seconds) {
    _places.step(seconds);
    widget.controller.frame.value++;
  }

  // ---- what happens

  void _sync() {
    if (_leaving) return;
    final first = !_started;
    if (first) {
      if (widget.covered) {
        // The picture above takes a moment to open.
        _wait = .4;
        return;
      }
      _started = true;
      _offerAll();
      _fillAt = _wait + .9;
      _places
        ..appear(_wait)
        ..after(_wait + .45, () => setState(() => _wordsIn = true))
        ..after(_wait + .55, () => setState(() => _buttonsIn = true));
      _walkAfter(_wait + 1.3);
    }
    final folder = widget.folder;
    if (widget.yields && folder == null) {
      // After this build: the page below changes with it.
      _places.after(.05, _settle);
      _wake();
      return;
    }
    for (final item in widget.heard) {
      if (!_heard.add(item.id)) continue;
      _waiting.add(item);
      if (first) _known.add(item.id);
    }
    if (folder != null) {
      if (_mode != _Mode.filling) {
        _mode = _Mode.filling;
        _foundNone = false;
        _places.light(null);
        _offerAll();
        _fillAt = math.max(_fillAt, _places.clock + (folder.reading ? .9 : .5));
      }
    } else if (_mode == _Mode.filling) {
      // The folder had nothing in it.
      _mode = _items.isEmpty ? _Mode.start : _Mode.gathering;
      _listenIn = false;
      _foundNone = widget.emptyFolder != null;
      _offerAll();
      _walkAfter(4);
    }
    _fillSoon(0);
    _wake();
  }

  Iterable<HomePlace> get _offering =>
      HomePlaces.order.map((index) => _places.places[index]);

  HomeFirstAction? _wayOf(HomePlace place) {
    if (_mode != _Mode.start || widget.ways.isEmpty) return null;
    final at = HomePlaces.order.indexOf(place.index);
    return _calm && at >= widget.ways.length
        ? null
        : widget.ways[at % widget.ways.length];
  }

  /// Without the walk every place shows its offer at once.
  void _offerAll() {
    for (final place in _offering) {
      final way = _calm ? _wayOf(place) : null;
      place
        ..showsGlyph = way != null
        ..glyph = way == null ? place.glyph : widget.glyphOf(way.icon);
    }
  }

  void _walkAfter(double delay) {
    final turn = ++_walkTurn;
    _places.after(delay, () {
      if (turn == _walkTurn) _walk();
    }, timed: true);
  }

  void _walk() {
    if (_mode != _Mode.start || _calm || _leaving) return;
    final offering = _offering.where(_places.isShown).toList();
    if (offering.isEmpty) return;
    _light(offering[(_way + 1) % offering.length]);
  }

  void _light(HomePlace place) {
    final way = _wayOf(place);
    if (way == null) return;
    _places.light(place, widget.glyphOf(way.icon));
    setState(() {
      _way = HomePlaces.order.indexOf(place.index);
      _foundNone = false;
    });
    _walkAfter(2.5);
  }

  void _tap(HomePlace place) {
    HapticFeedback.selectionClick();
    final lit = place.lit.target == 1;
    _places.ripple(place);
    if (place.art == null && (lit || _calm)) {
      _wayOf(place)?.onTap();
    } else if (place.art == null) {
      _light(place);
    } else {
      _items[place]?.onTap?.call();
    }
    _wake();
  }

  void _open(HomePlace place) {
    if (_items[place] case final item?) {
      item.onTap?.call();
    } else {
      _wayOf(place)?.onTap();
    }
  }

  String? _describe(HomePlace place) => _items[place] == null
      ? _wayOf(place)?.label
      : _items[place]!.onTap == null
      ? null
      : place.art?.label;

  // ---- filling

  void _fillSoon(double delay) {
    if (_nextDue) return;
    _nextDue = true;
    _places.after(math.max(delay, _fillAt - _places.clock), () {
      _nextDue = false;
      _fill();
    });
  }

  HomePlaceArt _artOf(HomeFirstItem item) =>
      _arts[item.id] ??= item.art(context, widget.glyphOf)
        ..load(createLocalImageConfiguration(context), () {
          if (mounted) _wake();
        });

  /// The next place to fill and what goes there, null when nothing new is
  /// left.
  (HomePlace, HomeFirstItem)? _next() {
    final free = _places.free;
    if (free.isEmpty) return null;
    for (final item in _waiting) {
      if (!_looks.contains(item.look)) return (free.first, item);
    }
    for (final place in free) {
      final own = widget.shelves[HomePlaces.slotOf[place.index]];
      if (own != null && !_looks.contains(own.look)) return (place, own);
    }
    for (final item in widget.shelves.nonNulls.followedBy(widget.spare)) {
      if (!_looks.contains(item.look)) return (free.first, item);
    }
    // Nine different covers are not there: a place shows its shelf's own.
    final folder = widget.folder;
    if (folder == null || folder.reading && _places.clock < _patience) {
      return null;
    }
    for (final place in free) {
      final own = widget.shelves[HomePlaces.slotOf[place.index]];
      if (own != null) return (place, own);
    }
    return null;
  }

  void _fill() {
    if (!mounted || _leaving || _places.isLanding) return;
    final next = _next();
    final folder = widget.folder;
    if (next == null) {
      _fillAt = double.negativeInfinity;
      final done =
          widget.shelves.nonNulls.isNotEmpty &&
          _items.isNotEmpty &&
          (_places.free.isEmpty || folder != null && !folder.reading);
      // More songs call again; so does the end of the wait for new covers.
      if (!done) return;
      _nextDue = true;
      _places.after(folder == null || !folder.reading ? 1.15 : .75, () {
        _nextDue = false;
        if (_next() == null) {
          _settle();
        } else {
          _fill();
        }
      }, timed: true);
      return;
    }
    final (place, item) = next;
    final art = _artOf(item);
    if (!art.ready && _waited < 1.2) {
      _waited += .08;
      _nextDue = true;
      _places.after(.08, () {
        _nextDue = false;
        _fill();
      }, timed: true);
      return;
    }
    _waited = 0;
    _looks.add(item.look);
    _waiting.remove(item);
    if (_mode == _Mode.filling) {
      if (_items.isEmpty) _fillingBegan();
      _items[place] = item;
      _places
        ..fill(place, art)
        ..ripple(place, .35);
      _fillAt = _places.clock + (folder!.reading ? .42 : .085);
      _fillSoon(0);
    } else {
      _land(item, art);
    }
    setState(() {});
  }

  void _fillingBegan() {
    _patience = _places.clock + 8;
    _places.after(8, () => _fillSoon(0), timed: true);
    // Songs that are all there at once need no button of their own.
    _places.after(.5, () {
      if (mounted && (widget.folder?.reading ?? false)) {
        setState(() => _listenIn = true);
      }
    }, timed: true);
  }

  /// Something was played for the first time, or a song was saved.
  void _land(HomeFirstItem item, HomePlaceArt art) {
    final place = _places.free.first;
    final firstOne = _items.isEmpty;
    _mode = _Mode.gathering;
    _offerAll();
    _items[place] = item;
    if (!_heard.contains(item.id) || _known.contains(item.id)) {
      _places
        ..light(null)
        ..fill(place, art)
        ..ripple(place, .8);
      _fillAt = _places.clock + .3;
      _fillSoon(0);
      return;
    }
    _first = firstOne ? item : null;
    _places.land(art, () {
      if (!mounted) return;
      HapticFeedback.lightImpact();
      _fillAt = _places.clock + .3;
      _fillSoon(0);
      if (!firstOne) return;
      _places.after(3.6, () => setState(() => _first = null), timed: true);
    });
  }

  void _settle() {
    if (_leaving) return;
    setState(() => _leaving = true);
    _walkTurn++;
    for (var slot = 0; slot < HomePlaces.count; slot++) {
      // The shelves' own covers are ready before the places arrive.
      widget.controller.slot(slot)?.art;
    }
    widget.controller
      ..reading = widget.folder?.reading ?? false
      ..stage = HomeFirstStage.settling;
    _places.settle();
    _wake();
  }

  // ---- the screen

  /// The heading and the line under it. The keys change with what is said,
  /// not with a count.
  ({(String, String) title, (String, String) line}) _words(
    BuildContext context,
  ) {
    final l10n = context.l10n;
    final folder = widget.folder;
    if (_mode == _Mode.filling && folder != null) {
      return (
        title: folder.songs == 0
            ? ('start', l10n.homeFirstTitle)
            : ('songs', l10n.homeFirstSongs(folder.songs)),
        line: folder.name.isEmpty
            ? ('library', l10n.navLibrary)
            : folder.reading
            ? ('adding', l10n.homeFirstAddingFolder(folder.name))
            : ('from', l10n.homeFirstFromFolder(folder.name)),
      );
    }
    if (_first case final first?) {
      return (
        title: (
          'first',
          switch (first.kind) {
            HomeFirstKind.song => l10n.homeFirstPlayedSong,
            HomeFirstKind.station => l10n.homeFirstPlayedStation,
            HomeFirstKind.episode => l10n.homeFirstPlayedPodcast,
            HomeFirstKind.book => l10n.homeFirstPlayedBook,
          },
        ),
        line: (
          first.id,
          first.artist.isEmpty
              ? first.title
              : l10n.homeFirstTitleByArtist(first.title, first.artist),
        ),
      );
    }
    if (_mode == _Mode.gathering) {
      return (
        title: ('filling', l10n.homeFirstFillingUp),
        line: (
          'count',
          l10n.homeFirstFilled(_items.length, _places.shown.length),
        ),
      );
    }
    final way = _calm
        ? null
        : _wayOf(_places.places[HomePlaces.order[math.max(0, _way)]]);
    return (
      title: ('start', l10n.homeFirstTitle),
      line: _foundNone
          ? ('none', l10n.homeFirstNoSongs(widget.emptyFolder ?? ''))
          : ('way ${way?.label}', way?.label ?? widget.hint),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final painter = HomePlacesPainter(
      places: _places,
      area: () => homeFirstRect(_grid, _screen),
      slot: widget.controller.slot,
      toLocal: _toLocal,
      miniPlayer: (size) => Offset(46, size.height - bottom + 36),
      colors: HomePlaceColors(Theme.of(context).colorScheme),
      describe: _describe,
      onTap: _open,
      repaint: widget.controller.frame,
    );
    final places = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTapUp: (details) {
        final place = _places.placeAt(details.localPosition);
        if (place != null) _tap(place);
      },
      child: CustomPaint(key: _screen, painter: painter, size: Size.infinite),
    );
    return RepaintBoundary(
      child: IgnorePointer(
        ignoring: _leaving,
        child: Stack(
          fit: StackFit.expand,
          children: [
            places,
            Padding(
              padding: EdgeInsets.only(bottom: bottom),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide =
                      constraints.maxWidth > constraints.maxHeight * 1.15;
                  final grid = IgnorePointer(
                    child: SizedBox.expand(key: _grid),
                  );
                  final rest = AnimatedOpacity(
                    opacity: _leaving ? 0 : 1,
                    duration: AppMotion.effectsFast(context, _still).duration,
                    curve: Curves.easeOut,
                    child: SingleChildScrollView(
                      primary: false,
                      padding: EdgeInsets.fromLTRB(
                        16,
                        wide ? 0 : 18,
                        16,
                        context.tokens.gapLg,
                      ),
                      child: _rest(context),
                    ),
                  );
                  if (wide) {
                    return Row(
                      children: [
                        Expanded(child: grid),
                        Expanded(child: Center(child: rest)),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      Expanded(child: grid),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: constraints.maxHeight,
                        ),
                        child: rest,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Rect _toLocal(Rect rect) {
    final box = _screen.currentContext?.findRenderObject();
    return box is RenderBox && box.attached
        ? rect.shift(-box.localToGlobal(Offset.zero))
        : rect;
  }

  Widget _rest(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (:title, :line) = _words(context);
    final folder = widget.folder;
    final size = AppMotion.surface(context);
    final offers = _mode != _Mode.filling;
    final listens =
        _mode == _Mode.filling && _listenIn && widget.onListen != null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Arrive(
              shown: _wordsIn,
              child: Column(
                children: [
                  _Swap(
                    key: const ValueKey('home-first-title'),
                    child: Semantics(
                      key: ValueKey(title.$1),
                      header: true,
                      liveRegion: _mode == _Mode.gathering,
                      child: RollingCountText(
                        title.$2,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.4,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: context.tokens.gapXs),
                  _Swap(
                    key: const ValueKey('home-first-line'),
                    child: RollingCountText(
                      line.$2,
                      key: ValueKey(line.$1),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _Room(
              motion: size,
              child: _mode == _Mode.filling && (folder?.reading ?? false)
                  ? Padding(
                      padding: const EdgeInsets.only(top: 14, bottom: 2),
                      child: SizedBox(
                        width: 200,
                        child: AppProgressIndicator.linear(
                          value: folder?.progress,
                        ),
                      ),
                    )
                  : null,
            ),
            _Room(
              motion: size,
              child: offers
                  ? _Arrive(
                      shown: _buttonsIn,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _lead(context, widget.lead),
                            const SizedBox(height: 8),
                            _HomeFirstPair(actions: widget.others),
                          ],
                        ),
                      ),
                    )
                  : listens
                  ? Padding(
                      padding: const EdgeInsets.only(top: 22),
                      child: SizedBox(
                        width: double.infinity,
                        child: _lead(
                          context,
                          HomeFirstAction(
                            icon: Icons.play_arrow,
                            label: context.l10n.homeFirstStartListening,
                            onTap: widget.onListen!,
                          ),
                        ),
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _lead(BuildContext context, HomeFirstAction action) =>
      ExpressiveButton(
        key: ValueKey('home-first-${action.icon.codePoint}'),
        onPressed: () {
          HapticFeedback.mediumImpact();
          action.onTap();
        },
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size.fromHeight(64)),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
          textStyle: WidgetStatePropertyAll(
            Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        icon: Icon(action.icon, size: 24),
        child: Text(action.label, textAlign: TextAlign.center),
      );
}

/// Two connected buttons with round ends, or one round button.
class _HomeFirstPair extends StatelessWidget {
  const _HomeFirstPair({required this.actions});

  final List<HomeFirstAction> actions;

  @override
  Widget build(BuildContext context) {
    const round = Radius.circular(28);
    const inner = Radius.circular(8);
    // Large text needs the whole width for one label.
    final stacked = MediaQuery.textScalerOf(context).scale(14) > 19;
    final buttons = [
      for (final (index, action) in actions.indexed)
        ExpressiveButton(
          key: ValueKey('home-first-${action.icon.codePoint}'),
          tonal: true,
          onPressed: action.onTap,
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size.fromHeight(56)),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: stacked
                    ? const BorderRadius.all(round)
                    : BorderRadiusDirectional.horizontal(
                        start: index == 0 ? round : inner,
                        end: index == actions.length - 1 ? round : inner,
                      ),
              ),
            ),
          ),
          icon: Icon(action.icon, size: 20),
          child: Text(
            action.label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
    ];
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: buttons,
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 3,
        children: [for (final button in buttons) Expanded(child: button)],
      ),
    );
  }
}

/// Rises into place with the first picture.
class _Arrive extends StatelessWidget {
  const _Arrive({required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatial(context, _still);
    return ExcludeSemantics(
      excluding: !shown,
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: motion.duration * .6,
        curve: Curves.easeOut,
        child: AnimatedSlide(
          offset: shown ? Offset.zero : const Offset(0, .3),
          duration: motion.duration,
          curve: motion.curve,
          child: child,
        ),
      ),
    );
  }
}

/// New words rise into the place of the old ones.
class _Swap extends StatelessWidget {
  const _Swap({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.effects(context, _still);
    return AnimatedSwitcher(
      duration: motion.duration,
      reverseDuration: motion.duration * .6,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.center, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final arrives = child.key == this.child.key;
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) => Opacity(
            opacity: animation.value,
            child: Transform.translate(
              offset: Offset(0, (1 - animation.value) * (arrives ? 12 : -8)),
              child: child,
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// Opens and closes the room of a part, which fades in and out of it.
class _Room extends StatelessWidget {
  const _Room({required this.motion, required this.child});

  final AppMotionSpec motion;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final part = child ?? const SizedBox(width: double.infinity);
    if (motion.duration == Duration.zero) return part;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: motion.duration,
      curve: motion.curve,
      child: AnimatedSwitcher(
        duration: motion.duration * .6,
        reverseDuration: motion.duration * .3,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [...previous, ?current],
        ),
        child: KeyedSubtree(
          key: ValueKey(switch (child) {
            null => 0,
            _Arrive() => 1,
            _ => 2,
          }),
          child: part,
        ),
      ),
    );
  }
}
