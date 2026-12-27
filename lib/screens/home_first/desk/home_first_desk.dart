import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/home_first/desk/desk_layout.dart';
import 'package:mornye/screens/home_first/desk/desk_words.dart';
import 'package:mornye/screens/home_first/home_first_flow.dart';
import 'package:mornye/screens/home_first/home_first_parts.dart';
import 'package:mornye/screens/home_first/home_first_scope.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/desktop/control_cursor.dart';
import 'package:mornye/widgets/desktop/folder_catcher.dart';
import 'package:mornye/widgets/expressive_actions.dart';
import 'package:mornye/widgets/mini_player_handoff.dart';

/// The first Home of a computer: the words beside nine places that the
/// pointer, the arrow keys and a folder held over the window all reach. It
/// lies over the whole page and leaves the title bar free.
class HomeFirstDesk extends HomeFirstWidget {
  const HomeFirstDesk({
    super.key,
    required super.controller,
    required super.content,
  });

  @override
  State<HomeFirstDesk> createState() => _HomeFirstDeskState();
}

class _HomeFirstDeskState extends HomeFirstFlow<HomeFirstDesk>
    implements FolderCatcher {
  @override
  final places = HomePlaces(HomePlacesForm.computer);

  @override
  HomeFirstTimes get times => const HomeFirstTimes(
    words: .18,
    buttons: .28,
    firstWay: 1.1,
    way: 2.6,
    listen: .75,
    bigFolder: 1.5,
    settled: 2.2,
  );

  final _screen = GlobalKey();
  final _grid = GlobalKey();

  /// Holds the keyboard for the places as one stop of Tab.
  final _keys = FocusNode(debugLabel: 'HomeFirstPlaces');

  HomePlace? _over;
  Timer? _left;

  /// The place the arrow keys are on.
  HomePlace? _chosen;

  /// A folder is held over the window.
  bool _holding = false;

  /// A folder was let go, and nothing of it is known yet.
  bool _dropped = false;
  Timer? _dropPatience;
  Offset? _dropPoint;

  @override
  void initState() {
    super.initState();
    FolderCatcher.add(this);
    // Before the arrow keys would move the focus.
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    _keys.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(HomeFirstDesk oldWidget) {
    // A folder that cannot be opened never starts to be read.
    final failed = content.unreadable && content.emptyFolder != null;
    if (content.folder != null || failed) _landed();
    if (failed && !oldWidget.content.unreadable) {
      foundNone = true;
      walkAfter(5);
    }
    super.didUpdateWidget(oldWidget);
    // Another set of offers, as with an extension that can search.
    _showOffers();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _showOffers();
  }

  @override
  void dispose() {
    FolderCatcher.remove(this);
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    _left?.cancel();
    _dropPatience?.cancel();
    _keys.dispose();
    super.dispose();
  }

  // ---- the offers

  /// Nine offers keep their places; fewer fill them in turn.
  @override
  ExpressiveAction? offerOf(HomePlace place) {
    final ways = content.ways;
    return ways.length == HomePlaces.count
        ? ways[place.index]
        : ways[HomePlaces.order.indexOf(place.index) % ways.length];
  }

  @override
  bool get walks =>
      super.walks && _over == null && _chosen == null && !_holding && !_dropped;

  @override
  Offset? get source =>
      _dropPoint ?? (content.asked ? places.middleOf(places.places[4]) : null);

  @override
  bool get readsAhead => true;

  @override
  double fillWait({required bool reading}) =>
      source != null ? .1 : super.fillWait(reading: reading);

  @override
  double fillPause({required bool reading}) => reading ? .15 : .1;

  void _showOffers() {
    if (mode != HomeFirstMode.start) return;
    for (final place in places.places) {
      final way = wayOf(place);
      if (way != null) place.glyph = content.glyphOf(way.icon);
    }
  }

  void _rest(double delay) {
    if (mode == HomeFirstMode.start && !leaving) places.light(null);
    walkAfter(delay);
    wake();
  }

  // ---- the pointer

  void _hover(Offset point) {
    final place = places.placeAt(point);
    if (place == _over) return;
    _left?.cancel();
    if (place == null) return _leave();
    setState(() {
      _over = place;
      _chosen = null;
    });
    places
      ..ringed = null
      ..quiet.target = mode == HomeFirstMode.start ? 1 : 0;
    light(place);
    wake();
  }

  /// Between two places the pointer is still among them for a moment.
  void _leave() {
    if (_over == null) return;
    _left?.cancel();
    _left = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      setState(() => _over = null);
      places.quiet.target = 0;
      walkAfter(1.4);
      wake();
    });
  }

  void _click(HomePlace place) {
    places.ripple(place);
    wake();
    open(place);
  }

  // ---- the keyboard

  bool get _inFront =>
      mounted &&
      !leaving &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  /// Whether no control has the keyboard: only what is around the page.
  bool get _keysAreFree {
    final focus = FocusManager.instance.primaryFocus;
    return focus == null || focus == _keys || _keys.ancestors.contains(focus);
  }

  static final _steps = {
    LogicalKeyboardKey.arrowLeft: (-1, 0),
    LogicalKeyboardKey.arrowRight: (1, 0),
    LogicalKeyboardKey.arrowUp: (0, -1),
    LogicalKeyboardKey.arrowDown: (0, 1),
  };

  KeyEventResult _onKey(KeyEvent event) =>
      _handles(event) ? KeyEventResult.handled : KeyEventResult.ignored;

  bool _handles(KeyEvent event) {
    if (event is KeyUpEvent || !_inFront || !_keysAreFree) return false;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return false;
    }
    final key = event.logicalKey;
    if (_steps[key] case final step?) return _step(step);
    if (event is! KeyDownEvent) return false;
    if (key == LogicalKeyboardKey.escape) {
      if (_chosen == null) return false;
      _choose(null);
      return true;
    }
    final enters =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        // Space stays the player's unless the places have the keyboard.
        key == LogicalKeyboardKey.space && _keys.hasPrimaryFocus;
    if (!enters) return false;
    if (_chosen case final place?) {
      _click(place);
      return true;
    }
    final action = _listen ?? (_offers ? content.lead : null);
    if (action == null || !buttonsIn) return false;
    action.onTap?.call();
    return true;
  }

  bool _step((int, int) step) {
    if (mode != HomeFirstMode.start || _holding || _dropped) return false;
    final chosen = _chosen;
    if (chosen == null) {
      _choose(_over ?? wayPlace);
      return true;
    }
    final column = (chosen.index % 3 + step.$1).clamp(0, 2);
    final row = (chosen.index ~/ 3 + step.$2).clamp(0, 2);
    _choose(places.places[row * 3 + column]);
    return true;
  }

  void _choose(HomePlace? place) {
    if (place == _chosen) return;
    setState(() => _chosen = place);
    places.ringed = place;
    if (place == null) {
      places.quiet.target = 0;
      _rest(.8);
    } else {
      places.quiet.target = 1;
      light(place);
      wake();
    }
  }

  void _onFocus() {
    if (!mounted || leaving) return;
    if (!_keys.hasPrimaryFocus) {
      _choose(null);
    } else if (_chosen == null && mode == HomeFirstMode.start) {
      _choose(wayPlace);
    }
  }

  // ---- a folder over the window

  @override
  bool get catches => _inFront && !content.covered;

  Offset _local(Offset point) {
    final box = _screen.currentContext?.findRenderObject();
    return box is RenderBox && box.attached ? box.globalToLocal(point) : point;
  }

  @override
  void hold(Offset? point) {
    if (!mounted) return;
    final holding = point != null;
    final at = holding ? _local(point) : null;
    if (_holding != holding) {
      _left?.cancel();
      setState(() {
        _holding = holding;
        _over = _chosen = null;
      });
      places
        ..ringed = null
        ..quiet.target = 0;
    }
    if (leaving) return;
    places.hold(at);
    if (at == null) return _rest(.8);
    final near = places.nearest(at);
    if (near.art != null) {
      places.light(null);
    } else if (near.lit.target == 0) {
      places.light(near, near.glyph);
    }
    wake();
  }

  @override
  void drop(Offset point) {
    if (!mounted || leaving) return;
    final at = _local(point);
    setState(() {
      _dropped = true;
      _dropPoint = at;
    });
    // A folder that never answers gives the page back.
    _dropPatience?.cancel();
    _dropPatience = Timer(const Duration(seconds: 8), dropIsEmpty);
    places
      ..light(null)
      ..ripple(places.nearest(at), 1.15);
    content.onDrop?.call();
    wake();
  }

  @override
  void dropIsEmpty() {
    if (!mounted || !_dropped) return;
    setState(() {
      _landed();
      _dropPoint = null;
    });
    walkAfter(.8);
    wake();
  }

  void _landed() {
    _dropPatience?.cancel();
    _dropped = false;
  }

  // ---- leaving for the page

  /// A place without a cover to become takes one that no other place does.
  @override
  void prepareToLeave() {
    final controller = widget.controller;
    final page = homeFirstScreenRect(context) ?? Rect.zero;
    final there = [
      for (final slot in controller.slots)
        if (controller.slot(slot)!.rect case final rect?)
          if (rect.overlaps(page)) slot,
    ];
    final spare = there.where((slot) => !places.slotOf.contains(slot)).iterator;
    for (final (index, _) in places.form.leaving) {
      if (controller.slot(places.slotOf[index])?.rect != null) continue;
      places.slotOf[index] = spare.moveNext() ? spare.current : -1;
    }
    if (_keys.hasFocus) _keys.unfocus();
  }

  // ---- the screen

  bool get _offers => mode != HomeFirstMode.filling && !_holding && !_dropped;

  ExpressiveAction? get _listen =>
      mode == HomeFirstMode.filling &&
          listenIn &&
          !_holding &&
          content.onListen != null
      ? ExpressiveAction(
          icon: Icons.play_arrow,
          label: context.l10n.homeFirstStartListening,
          onTap: content.onListen,
        )
      : null;

  @override
  ({(String, String) title, (String, String) line}) words(
    BuildContext context,
  ) {
    final l10n = context.l10n;
    if (_holding) {
      return (
        title: ('drop', l10n.onboardingFolderDrop),
        line: ('joins', l10n.onboardingFolderJoins),
      );
    }
    if (_dropped) {
      return (
        title: ('start', l10n.homeFirstTitle),
        line: ('joins', l10n.onboardingFolderJoins),
      );
    }
    return super.words(context);
  }

  IconData? _lineIcon(String line) => switch (line) {
    'joins' => Icons.download,
    'adding' => Icons.folder,
    'from' => Icons.check,
    'none' || 'unreadable' => Icons.folder_off,
    'library' => Icons.library_music,
    'count' => null,
    _ when mode == HomeFirstMode.start => calm ? null : wayOf(wayPlace)?.icon,
    // What was just played.
    _ => Icons.music_note,
  };

  DeskTexts _texts(BuildContext context) {
    final l10n = context.l10n;
    return (
      titles: [
        l10n.homeFirstTitle,
        l10n.onboardingFolderDrop,
        l10n.homeFirstSongs(20000),
        l10n.homeFirstPlayedSong,
        l10n.homeFirstPlayedStation,
        l10n.homeFirstPlayedPodcast,
        l10n.homeFirstPlayedBook,
        l10n.homeFirstFillingUp,
      ],
      lines: [
        for (final way in content.ways) way.label,
        l10n.onboardingFolderJoins,
        l10n.libraryScanFailedEmpty,
        if (calm) content.hint,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    final direction = Directionality.of(context);
    return IgnorePointer(
      ignoring: leaving,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final layout = HomeFirstDeskLayout.of(
            constraints.biggest,
            inset: inset,
            direction: direction,
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(child: _picture(context)),
              if (layout.narrow)
                Positioned.fromRect(
                  rect: layout.words,
                  child: _stacked(context, layout),
                )
              else ...[
                Positioned.fromRect(
                  rect: layout.grid,
                  child: IgnorePointer(child: SizedBox.expand(key: _grid)),
                ),
                Positioned.fromRect(
                  rect: layout.words,
                  child: Center(
                    child: _words(context, layout, layout.words.height),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _picture(BuildContext context) => Focus(
    focusNode: _keys,
    includeSemantics: false,
    canRequestFocus: mode == HomeFirstMode.start && !leaving,
    child: MouseRegion(
      opaque: false,
      hitTestBehavior: HitTestBehavior.deferToChild,
      cursor: controlCursor(context),
      onHover: (event) => _hover(event.localPosition),
      onExit: (_) => _leave(),
      child: GestureDetector(
        behavior: HitTestBehavior.deferToChild,
        excludeFromSemantics: true,
        onTapUp: (details) {
          final place = places.placeAt(details.localPosition);
          if (place != null) _click(place);
        },
        child: CustomPaint(
          key: _screen,
          size: Size.infinite,
          painter: HomePlacesPainter(
            places: places,
            area: () => homeFirstRect(_grid, _screen),
            slot: widget.controller.slot,
            toLocal: (rect) => homeFirstLocal(rect, _screen),
            miniPlayer: (size) => switch (MiniPlayerHandoff.barCover()) {
              final cover? => _local(cover.center),
              null => size.bottomCenter(Offset.zero),
            },
            colors: HomePlaceColors(Theme.of(context).colorScheme),
            describe: describe,
            onTap: open,
            takesShapesOnly: true,
            repaint: widget.controller.frame,
          ),
        ),
      ),
    ),
  );

  /// The words over the places, which take the room that is left.
  Widget _stacked(BuildContext context, HomeFirstDeskLayout layout) => Column(
    children: [
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: layout.words.height),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _words(context, layout, layout.words.height),
        ),
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = math.min(
              math.min(constraints.maxWidth, constraints.maxHeight),
              HomeFirstDeskLayout.narrowPitch * 3,
            );
            return Center(
              child: IgnorePointer(
                child: SizedBox.square(
                  key: _grid,
                  dimension: math.max(0, side),
                ),
              ),
            );
          },
        ),
      ),
    ],
  );

  /// [action] with the glyph its place shows.
  ExpressiveAction _drawn(ExpressiveAction action) => ExpressiveAction(
    icon: content.glyphOf(action.icon),
    label: action.label,
    onTap: action.onTap,
  );

  Widget _words(BuildContext context, HomeFirstDeskLayout layout, double room) {
    final (:title, :line) = words(context);
    final folder = content.folder;
    final icon = _lineIcon(line.$1);
    return AnimatedOpacity(
      opacity: leaving ? 0 : 1,
      duration: AppMotion.effectsFast(context, homeFirstStill).duration,
      curve: Curves.easeOut,
      child: SingleChildScrollView(
        primary: false,
        clipBehavior: Clip.none,
        child: HomeFirstDeskWords(
          fontSize: layout.fontSize,
          narrow: layout.narrow,
          room: room,
          texts: _texts(context),
          title: title,
          line: line,
          lineIcon: icon == null ? null : content.glyphOf(icon),
          chosen: _chosen != null,
          live: mode == HomeFirstMode.gathering,
          wordsIn: wordsIn,
          buttonsIn: buttonsIn,
          offers: _offers,
          lead: _drawn(content.lead),
          others: content.others.map(_drawn).toList(),
          listen: switch (_listen) {
            final listen? => _drawn(listen),
            null => null,
          },
          reading:
              mode == HomeFirstMode.filling &&
              !_holding &&
              (folder?.reading ?? false),
          progress: folder?.progress,
          hint: context.l10n.onboardingFolderDropHint,
        ),
      ),
    );
  }
}
