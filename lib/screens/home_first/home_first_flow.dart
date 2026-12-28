import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/home_first/home_first_scope.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/expressive_actions.dart';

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

/// What the page tells the first Home.
class HomeFirstContent {
  const HomeFirstContent({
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
    this.unreadable = false,
    this.asked = false,
    this.onDrop,
    required this.onListen,
    required this.covered,
    required this.yields,
  });

  /// The theme's own glyph for an icon.
  final IconData Function(IconData icon) glyphOf;

  /// What the places offer, in turn.
  final List<ExpressiveAction> ways;

  /// Said under the heading where the offers do not take turns.
  final String hint;
  final ExpressiveAction lead;
  final List<ExpressiveAction> others;

  /// What the shelf cover of each slot shows, null for one without.
  final List<HomeFirstItem?> shelves;

  /// More songs, for slots that look alike.
  final List<HomeFirstItem> spare;

  /// What was played here, oldest first.
  final List<HomeFirstItem> heard;
  final HomeFirstFolder? folder;

  /// The folder that was read without a song in it.
  final String? emptyFolder;

  /// Whether that folder could not be read at all.
  final bool unreadable;

  /// Whether the person added the folder on this page.
  final bool asked;

  /// A folder was dropped on the page.
  final VoidCallback? onDrop;

  /// Plays what the Library already has, null when there is nothing to play
  /// or something plays.
  final VoidCallback? onListen;

  /// Whether the last picture of the first run still covers the page.
  final bool covered;

  /// Whether the page below has something that must not stay covered.
  final bool yields;
}

enum HomeFirstMode {
  /// Nothing yet: the places offer what there is to listen to.
  start,

  /// What was played or downloaded takes a place each.
  gathering,

  /// A folder's covers fill the places.
  filling,
}

/// When things happen on the first Home, in seconds.
class HomeFirstTimes {
  const HomeFirstTimes({
    this.words = .45,
    this.buttons = .55,
    this.firstWay = 1.3,
    this.way = 2.5,
    this.listen = .5,
    this.bigFolder = .75,
    this.settled = 1.7,
  });

  final double words;
  final double buttons;
  final double firstWay;

  /// How long one offer stays lit.
  final double way;

  /// From a folder's first cover to the button that plays it.
  final double listen;

  /// The pause before the places leave a folder that is still being read.
  final double bigFolder;

  /// How long the page takes to come in.
  final double settled;
}

abstract class HomeFirstWidget extends StatefulWidget {
  const HomeFirstWidget({
    super.key,
    required this.controller,
    required this.content,
  });

  final HomeFirstController controller;
  final HomeFirstContent content;
}

/// The first Home: nine places that light up for what the app can play, fill
/// with the covers of what comes, and leave for the page's shelves. Phones
/// and computers only draw it differently.
abstract class HomeFirstFlow<T extends HomeFirstWidget> extends State<T>
    with SingleTickerProviderStateMixin<T> {
  HomePlaces get places;
  HomeFirstTimes get times => const HomeFirstTimes();
  HomeFirstContent get content => widget.content;

  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  Timer? _sleep;
  bool _visible = true;

  HomeFirstMode mode = HomeFirstMode.start;
  bool _started = false;
  bool wordsIn = false;
  bool buttonsIn = false;
  bool listenIn = false;
  bool leaving = false;

  /// Nothing changes by itself with a screen reader or reduced motion.
  bool calm = false;

  // The offer that is lit.
  int _way = -1;
  int _walkTurn = 0;

  // What fills the places.
  final _arts = <String, HomePlaceArt>{};
  final items = <HomePlace, HomeFirstItem>{};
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
  bool foundNone = false;

  /// What was just played for the first time.
  HomeFirstItem? _first;

  // ---- what a screen adds

  /// What [place] offers.
  ExpressiveAction? offerOf(HomePlace place) {
    final at = HomePlaces.order.indexOf(place.index);
    return calm && at >= content.ways.length
        ? null
        : content.ways[at % content.ways.length];
  }

  /// Whether the offers take turns now.
  bool get walks => !calm;

  /// Where the covers of [folder] fly from, null for out of their places.
  Offset? get source => null;

  /// Whether a folder's covers load before their turn, as for a burst.
  bool get readsAhead => false;

  /// Seconds until the first cover of a folder.
  double fillWait({required bool reading}) => reading ? .9 : .5;

  /// Seconds from one cover to the next.
  double fillPause({required bool reading}) => reading ? .42 : .085;

  /// The page below is about to come in.
  void prepareToLeave() {}

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    // A smaller motion budget still offers one thing at a time. A screen
    // reader or reduced motion keeps all the offers in place.
    final calm =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    places.still =
        calm ||
        !MaterialMotionScope.of(
          context,
          MotionArea.pictures,
        ).atLeast(MaterialMotionTier.mid);
    if (this.calm != calm) {
      this.calm = calm;
      if (_started && !leaving && mode == HomeFirstMode.start) {
        places.light(null);
        _offerAll();
        walkAfter(times.firstWay);
      }
    }
    widget.controller.places = places;
    _sync();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _sleep?.cancel();
    _ticker.dispose();
    if (widget.controller.places == places) widget.controller.places = null;
    for (final art in _arts.values) {
      art.dispose();
    }
    places.dispose();
    super.dispose();
  }

  // ---- time

  void wake() {
    _sleep?.cancel();
    _sleep = null;
    if (!_visible || _ticker.isActive) return;
    _last = Duration.zero;
    unawaited(_ticker.start().orCancel.catchError((_) {}));
  }

  void _tick(Duration now) {
    final passed = (now - _last).inMicroseconds / 1e6;
    _last = now;
    _step(math.min(passed, .05) / MotionPace.timeScale);
    if (!mounted) return;
    if (places.isSettled &&
        (places.still || places.sinceSettled! > times.settled)) {
      _ticker.stop();
      widget.controller.stage = HomeFirstStage.off;
      return;
    }
    if (leaving || places.isMoving) return;
    // Nothing moves until something is due.
    _ticker.stop();
    final next = places.untilNext;
    if (next == null) return;
    _sleep = Timer(
      Duration(microseconds: (next * MotionPace.timeScale * 1e6).ceil()),
      () {
        _sleep = null;
        _step(next);
        wake();
      },
    );
  }

  void _step(double seconds) {
    if (leaving) {
      for (final place in places.places) {
        final slot = widget.controller.slot(places.slotOf[place.index]);
        if (place.landed && slot != null && slot.dissolves && slot.arrived) {
          place.faded.target = 1;
        }
      }
    }
    places.step(seconds);
    widget.controller.frame.value++;
  }

  // ---- what happens

  void _sync() {
    if (leaving) return;
    final first = !_started;
    if (first) {
      if (content.covered) {
        // The picture above takes a moment to open.
        _wait = .4;
        return;
      }
      _started = true;
      _offerAll();
      _fillAt = _wait + .9;
      places
        ..appear(_wait)
        ..after(_wait + times.words, () => setState(() => wordsIn = true))
        ..after(_wait + times.buttons, () => setState(() => buttonsIn = true));
      walkAfter(_wait + times.firstWay);
    }
    final folder = content.folder;
    if (content.yields && folder == null) {
      // After this build: the page below changes with it.
      places.after(.05, _settle);
      wake();
      return;
    }
    for (final item in content.heard) {
      if (!_heard.add(item.id)) continue;
      _waiting.add(item);
      if (first) _known.add(item.id);
    }
    if (folder != null) {
      if (readsAhead) {
        content.shelves.nonNulls
            .followedBy(content.spare)
            .take(HomePlaces.count)
            .forEach(_artOf);
      }
      if (mode != HomeFirstMode.filling) {
        mode = HomeFirstMode.filling;
        foundNone = false;
        places.light(null);
        _offerAll();
        _fillAt = math.max(
          _fillAt,
          places.clock + fillWait(reading: folder.reading),
        );
      }
    } else if (mode == HomeFirstMode.filling) {
      // The folder had nothing in it.
      mode = items.isEmpty ? HomeFirstMode.start : HomeFirstMode.gathering;
      listenIn = false;
      foundNone = content.emptyFolder != null;
      _offerAll();
      walkAfter(4);
    }
    _fillSoon(0);
    wake();
  }

  Iterable<HomePlace> get _offering =>
      HomePlaces.order.map((index) => places.places[index]);

  ExpressiveAction? wayOf(HomePlace place) =>
      mode != HomeFirstMode.start || content.ways.isEmpty
      ? null
      : offerOf(place);

  /// Without the walk every place shows its offer at once.
  void _offerAll() {
    for (final place in _offering) {
      final way = calm ? wayOf(place) : null;
      place
        ..showsGlyph = way != null
        ..glyph = way == null ? place.glyph : content.glyphOf(way.icon);
    }
  }

  void walkAfter(double delay) {
    final turn = ++_walkTurn;
    if (!walks) return;
    places.after(delay, () {
      if (turn == _walkTurn) _walk();
    }, timed: true);
  }

  void _walk() {
    if (mode != HomeFirstMode.start || !walks || leaving) return;
    final offering = _offering.where(places.isShown).toList();
    if (offering.isEmpty) return;
    light(offering[(_way + 1) % offering.length]);
  }

  void light(HomePlace place) {
    final way = wayOf(place);
    if (way == null) return;
    places.light(place, content.glyphOf(way.icon));
    setState(() {
      _way = HomePlaces.order.indexOf(place.index);
      foundNone = false;
    });
    walkAfter(times.way);
  }

  /// The place that is lit, or was last.
  HomePlace get wayPlace => places.places[HomePlaces.order[math.max(0, _way)]];

  /// Whether an offer was lit yet.
  bool get hasWay => _way >= 0;

  void tap(HomePlace place) {
    HapticFeedback.selectionClick();
    final lit = place.lit.target == 1;
    places.ripple(place);
    if (place.art == null && (lit || calm)) {
      wayOf(place)?.onTap?.call();
    } else if (place.art == null) {
      light(place);
    } else {
      items[place]?.onTap?.call();
    }
    wake();
  }

  void open(HomePlace place) {
    if (items[place] case final item?) {
      item.onTap?.call();
    } else {
      wayOf(place)?.onTap?.call();
    }
  }

  String? describe(HomePlace place) => items[place] == null
      ? wayOf(place)?.label
      : items[place]!.onTap == null
      ? null
      : place.art?.label;

  // ---- filling

  void _fillSoon(double delay) {
    if (_nextDue) return;
    _nextDue = true;
    places.after(math.max(delay, _fillAt - places.clock), () {
      _nextDue = false;
      _fill();
    });
  }

  HomePlaceArt _artOf(HomeFirstItem item) =>
      _arts[item.id] ??= item.art(context, content.glyphOf)
        ..load(createLocalImageConfiguration(context), () {
          if (mounted) wake();
        });

  HomeFirstItem? _ownOf(HomePlace place) {
    final slot = places.slotOf[place.index];
    return slot < 0 ? null : content.shelves.elementAtOrNull(slot);
  }

  /// The next place to fill and what goes there, null when nothing new is
  /// left.
  (HomePlace, HomeFirstItem)? _next() {
    final free = places.free;
    if (free.isEmpty) return null;
    for (final item in _waiting) {
      if (!_looks.contains(item.look)) return (free.first, item);
    }
    if (readsAhead) {
      // The middle comes first, and leaves the others what is theirs unless
      // there are too few songs.
      final own = free.map(_ownOf).nonNulls.map((item) => item.look).toSet();
      final item = [
        ?_ownOf(free.first),
        ...content.spare.where((item) => !own.contains(item.look)),
        ...content.shelves.nonNulls,
      ].where((item) => !_looks.contains(item.look)).firstOrNull;
      if (item != null) return (free.first, item);
    }
    for (final place in free) {
      final own = _ownOf(place);
      if (own != null && !_looks.contains(own.look)) return (place, own);
    }
    final all = content.shelves.nonNulls.followedBy(content.spare);
    for (final item in all) {
      if (!_looks.contains(item.look)) return (free.first, item);
    }
    // Nine different covers are not there: a place shows its shelf's own.
    final folder = content.folder;
    if (folder == null || folder.reading && places.clock < _patience) {
      return null;
    }
    for (final place in free) {
      if (_ownOf(place) case final own?) return (place, own);
    }
    return null;
  }

  void _fill() {
    if (!mounted || leaving || places.isLanding) return;
    final next = _next();
    final folder = content.folder;
    if (next == null) {
      _fillAt = double.negativeInfinity;
      final done =
          content.shelves.nonNulls.isNotEmpty &&
          items.isNotEmpty &&
          (places.free.isEmpty || folder != null && !folder.reading);
      // More songs call again; so does the end of the wait for new covers.
      if (!done) return;
      _nextDue = true;
      final reading = folder != null && folder.reading;
      places.after(reading ? times.bigFolder : 1.15, () {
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
      places.after(.08, () {
        _nextDue = false;
        _fill();
      }, timed: true);
      return;
    }
    _waited = 0;
    _looks.add(item.look);
    _waiting.remove(item);
    if (mode == HomeFirstMode.filling) {
      if (items.isEmpty) _fillingBegan();
      items[place] = item;
      final from = source;
      places.fill(place, art, from: from);
      if (from == null) places.ripple(place, .35);
      _fillAt = places.clock + fillPause(reading: folder!.reading);
      _fillSoon(0);
    } else {
      _land(item, art);
    }
    setState(() {});
  }

  void _fillingBegan() {
    _patience = places.clock + 8;
    places.after(8, () => _fillSoon(0), timed: true);
    // Songs that are all there at once need no button of their own.
    places.after(times.listen, () {
      if (mounted && (content.folder?.reading ?? false)) {
        setState(() => listenIn = true);
      }
    }, timed: true);
  }

  /// Something was played for the first time, or a song was saved.
  void _land(HomeFirstItem item, HomePlaceArt art) {
    final place = places.free.first;
    final firstOne = items.isEmpty;
    mode = HomeFirstMode.gathering;
    _offerAll();
    items[place] = item;
    if (!_heard.contains(item.id) || _known.contains(item.id)) {
      places
        ..light(null)
        ..fill(place, art)
        ..ripple(place, .8);
      _fillAt = places.clock + .3;
      _fillSoon(0);
      return;
    }
    _first = firstOne ? item : null;
    places.land(art, () {
      if (!mounted) return;
      HapticFeedback.lightImpact();
      _fillAt = places.clock + .3;
      _fillSoon(0);
      if (!firstOne) return;
      places.after(3.6, () => setState(() => _first = null), timed: true);
    });
  }

  void _settle() {
    if (leaving) return;
    setState(() => leaving = true);
    _walkTurn++;
    prepareToLeave();
    if (!places.still) {
      for (final slot in places.slotOf) {
        // The shelves' own covers are ready before the places arrive.
        widget.controller.slot(slot)?.art;
      }
    }
    widget.controller
      ..reading = content.folder?.reading ?? false
      ..stage = HomeFirstStage.settling;
    places.settle();
    wake();
  }

  // ---- the words

  /// The heading and the line under it. The keys change with what is said,
  /// not with a count.
  ({(String, String) title, (String, String) line}) words(
    BuildContext context,
  ) {
    final l10n = context.l10n;
    final folder = content.folder;
    if (mode == HomeFirstMode.filling && folder != null) {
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
    if (mode == HomeFirstMode.gathering) {
      return (
        title: ('filling', l10n.homeFirstFillingUp),
        line: (
          'count',
          l10n.homeFirstFilled(items.length, places.shown.length),
        ),
      );
    }
    final way = calm ? null : wayOf(wayPlace);
    return (
      title: ('start', l10n.homeFirstTitle),
      line: !foundNone
          ? ('way ${way?.label}', way?.label ?? content.hint)
          : content.unreadable
          ? ('unreadable', l10n.libraryScanFailedEmpty)
          : ('none', l10n.homeFirstNoSongs(content.emptyFolder ?? '')),
    );
  }
}
