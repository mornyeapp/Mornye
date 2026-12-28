import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/routes/player_morph.dart'
    show MiniPlayerTitle, PlayerMorphCopy, playerMorphsParts;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart'
    show wideCollection;
import 'package:mornye/widgets/expressive_navigation_bar.dart'
    show FloatingChromeSurface;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/row_player_face.dart';

/// The floating mini player, as the song rows see it.
abstract interface class RowPlayerDock {
  BuildContext get context;

  /// The space both the card and the rows are measured in.
  RenderObject? get geometryRoot;

  /// Where the card rests, whether or not it shows now.
  Rect? get restingCard;

  /// Where the card's two lines rest.
  Rect? get restingTitles;

  /// The height the chrome keeps free for the card at this moment.
  double get room;

  /// Whether the card shares a row with the navigation bar.
  bool get besideBar;

  /// Whether the card has a song to show.
  bool get hasSong;

  void openPlayer();

  /// The card's buttons and progress line without its cover and lines,
  /// drawn as a [PlayerMorphCopy].
  Widget buildCopy(BuildContext context);
}

/// The place of the player while a song row holds it.
typedef RowPlayerCard = ({
  Rect surface,
  Rect artwork,
  MiniPlayerTitle? title,
  MiniPlayerCard look,
});

/// Decides who shows the player on a collection page of the Material style:
/// the row of the song that plays, or the floating mini player once that row
/// has left the page. The card moves between them, never two of them.
class RowPlayer {
  RowPlayer._() {
    NowPlayingRoute.moving.addListener(_onPlayerMoves);
  }

  static final RowPlayer instance = RowPlayer._();

  /// How much of the floating card shows: 1 in place, 0 while a row holds
  /// the player or the card is on its way.
  final ValueNotifier<double> dockShown = ValueNotifier(1);

  /// The share of its place in the chrome the hidden card leaves to the page.
  final ValueNotifier<double> clearance = ValueNotifier(0);

  /// That share in dp, from the top of the chrome.
  double get clearedHeight => clearance.value * (_dock?.room ?? 0);

  /// Whether the floating card belongs to [scaffold].
  bool docksIn(ScaffoldState? scaffold) =>
      _dock != null && identical(_shell, scaffold);
  ScaffoldState? _shell;

  /// The row that holds the player, null while the floating card does.
  final ValueNotifier<RowPlayerRowState?> holder = ValueNotifier(null);

  RowPlayerDock? _dock;
  final _rows = <RowPlayerRowState>[];
  _Flight? _flight;
  OverlayEntry? _entry;
  final _frame = _Frame();
  Ticker? _ticker;
  Duration _lastTick = Duration.zero;
  bool _scheduled = false;
  bool _still = false;

  /// Playback ended in a row: the floating card has nothing to come back for.
  bool _over = false;

  final _rise = StageSpring(1, stiffness: 340, damping: 1);
  final _clear = StageSpring(0, stiffness: 340, damping: 1);

  /// How far a row's middle passes the floating card's before one takes
  /// over from the other, and how much of a row has to show under the bar.
  static const _takesAbove = 10.0;
  static const _leavesBelow = 2.0;
  static const _takesVisible = 60.0;
  static const _leavesVisible = 48.0;

  void attachDock(RowPlayerDock dock) {
    _dock = dock;
    _shell = Scaffold.maybeOf(dock.context);
    _over = false;
    schedule();
  }

  void detachDock(RowPlayerDock dock) {
    if (!identical(_dock, dock)) return;
    _dock = null;
    _shell = null;
    _land();
    holder.value = null;
    _rise.jump(1);
    _clear.jump(0);
    _publish();
  }

  /// A song starts where none played, in a row or in the floating card.
  void dockArrives() {
    _over = false;
    settleInPlace();
  }

  void _attach(RowPlayerRowState row) {
    _rows.add(row);
    schedule();
  }

  void _detach(RowPlayerRowState row) {
    _rows.remove(row);
    if (_flight?.to == row) _flight!.to = null;
    schedule();
  }

  /// The next change of hands happens in place, as when a selection starts.
  void settleInPlace() {
    _still = true;
    schedule();
  }

  /// Asks again who holds the player, once this frame is laid out.
  void schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _scheduled = false;
        _evaluate();
        _still = false;
        for (final row in [..._rows]) {
          if (row.widget.leaving) row.widget.onReleased();
        }
      })
      ..ensureVisualUpdate();
  }

  void _onPlayerMoves() {
    if (NowPlayingRoute.moving.value) _land();
    if (_dock != null && _rows.isNotEmpty) schedule();
  }

  /// The place of the player while a row holds it.
  RowPlayerCard? get card {
    final root = _dock?.geometryRoot;
    return root == null ? null : holder.value?.card(root);
  }

  void _evaluate() {
    final dock = _dock;
    if (dock == null || !dock.context.mounted) return;
    // Under the full player or another page over the shell all stays as is.
    if (!TickerMode.getValuesNotifier(dock.context).value.enabled) return;
    final root = dock.geometryRoot;
    final rest = dock.restingCard;
    if (root == null || rest == null) {
      _holdBy(null, moves: false);
      return;
    }

    final before = holder.value;
    RowPlayerRowState? next;
    if (dock.hasSong) {
      for (final row in _rows) {
        if (!_fits(row, root, rest)) continue;
        next = row;
        if (row == before) break;
      }
    }
    if (!dock.hasSong && before != null) _over = true;
    final still =
        _still ||
        NowPlayingRoute.moving.value ||
        MediaQuery.disableAnimationsOf(dock.context);
    // Under a sheet the player changes hands in place.
    final moves =
        !still &&
        !Navigator.of(dock.context, rootNavigator: true).canPop() &&
        ((next ?? before)?._route?.isCurrent ?? true);
    // A bar on the card's row never jumps, not as the row's page leaves.
    final slides = moves || dock.besideBar && !still;

    if (next != before) {
      var from = before?.bounds(root) ?? before?.lastBounds;
      // A row flung far past the edge leaves from there.
      if (from != null && from.center.dy > rest.center.dy) {
        from = from.shift(Offset(0, rest.center.dy - from.center.dy));
      }
      final wasShown = next?.shown.value ?? false;
      // A row that comes up from behind the card takes it in flight. One
      // already in view, as on a page just opened, only sends it away.
      final flies =
          moves &&
          dock.hasSong &&
          (_flight != null ||
              (before == null
                  ? !wasShown
                  : next != null || _leftDownwards(before, root, rest)));
      if (flies) {
        _fly(
          from: _flight == null ? (before == null ? rest : from!) : null,
          to: next,
          was: before?.widget.leaving ?? false ? before?.item : null,
          fromFill: before?.fill,
        );
      }
      _holdBy(next, moves: slides, flies: flies);
    } else if (_flight == null && !slides) {
      _holdBy(next, moves: false);
    }
    for (final row in _rows) {
      final box = row.bounds(root);
      if (box != null) row.lastBounds = box;
      row.shown.value =
          row.widget.leaving ||
          _flight == null &&
              (row == next ||
                  box == null ||
                  box.center.dy < rest.center.dy - _takesAbove);
    }
  }

  bool _fits(RowPlayerRowState row, RenderObject root, Rect rest) {
    if (row.widget.leaving || !row.settled) return false;
    final box = row.bounds(root);
    if (box == null) return false;
    final holds = row == holder.value;
    final visible = box.bottom - row.topInset;
    final above = rest.center.dy - box.center.dy;
    return holds
        ? visible >= _leavesVisible && above >= -_leavesBelow
        : visible > _takesVisible && above > _takesAbove;
  }

  /// Whether [row] gives the player away at the card's own edge of the page,
  /// or by its song ending there. Under the bar the card rises instead.
  bool _leftDownwards(RowPlayerRowState row, RenderObject root, Rect rest) {
    if (!row.settled) return false;
    if (row.widget.leaving || !row.mounted) return true;
    final box = row.bounds(root);
    return box != null && box.center.dy > rest.center.dy;
  }

  void _holdBy(
    RowPlayerRowState? row, {
    required bool moves,
    bool flies = false,
  }) {
    holder.value = row;
    final away = row != null;
    final rest = away || _over ? 0.0 : 1.0;
    // A bar on the card's row stays put when the card does not come back.
    final clear = away || _over && (_dock?.besideBar ?? false) ? 1.0 : 0.0;
    if (!flies) _land();
    if (!moves) {
      _rise.jump(rest);
      _clear.jump(clear);
    } else {
      flies ? _rise.jump(0) : _rise.target = rest;
      _clear.target = clear;
      _run();
    }
    _publish();
  }

  void _fly({
    required Rect? from,
    required RowPlayerRowState? to,
    required MediaItem? was,
    required Color? fromFill,
  }) {
    final under = _flight;
    final start = from ?? under!.rect;
    _flight = _Flight(
      from: start,
      fromLook: under?.look ?? (holder.value == null ? 1 : 0),
      fromFill: under?.fill ?? fromFill,
      to: to,
      was: was,
      topInset: to?.topInset ?? holder.value?.topInset ?? 0,
      theme: (to ?? holder.value)?.theme ?? under?.theme,
    );
    if (_entry == null) {
      final overlay = Navigator.maybeOf(
        _dock!.context,
        rootNavigator: true,
      )?.overlay;
      if (overlay == null) {
        _flight = null;
        return;
      }
      _FlightCard? card;
      _entry = OverlayEntry(
        builder: (context) => ListenableBuilder(
          listenable: _frame,
          builder: (context, _) {
            final flight = _flight;
            final dock = _dock;
            if (flight == null || dock == null) return const SizedBox.shrink();
            // The card follows the frames of its flight by itself.
            final shown = card;
            return shown != null && identical(shown.flight, flight)
                ? shown
                : card = _FlightCard(flight: flight, dock: dock, frame: _frame);
          },
        ),
      );
      overlay.insert(_entry!);
    }
    _aim();
    _run();
  }

  /// Follows the end of the flight, which a scroll may move meanwhile.
  bool _aim() {
    final flight = _flight!;
    final root = _dock?.geometryRoot;
    final target = root == null
        ? null
        : flight.to?.bounds(root) ?? _dock!.restingCard;
    if (target == null) return false;
    flight.aim(target);
    _frame.next();
    return true;
  }

  void _run() {
    if (_ticker?.isActive ?? false) return;
    _lastTick = Duration.zero;
    (_ticker ??= Ticker(_tick, debugLabel: 'RowPlayer')).start();
  }

  void _tick(Duration elapsed) {
    final seconds =
        math.min(
          (elapsed - _lastTick).inMicroseconds / Duration.microsecondsPerSecond,
          0.05,
        ) /
        MotionPace.timeScale;
    _lastTick = elapsed;
    _rise.step(seconds);
    _clear.step(seconds);
    if (_flight case final flight?) {
      flight.step(seconds);
      if (!_aim() || flight.done) _land();
    }
    _publish();
    if (_flight == null && _rise.isResting && _clear.isResting) _stop();
  }

  void _stop() {
    _ticker?.dispose();
    _ticker = null;
  }

  /// Ends a flight: the row or the floating card shows itself again.
  void _land() {
    final flight = _flight;
    if (flight == null) return;
    _flight = null;
    _entry
      ?..remove()
      ..dispose();
    _entry = null;
    if (flight.to case final row?) {
      if (row.mounted) row.shown.value = true;
    } else if (holder.value == null && !_over) {
      _rise.jump(1);
    }
    _publish();
    if (_rise.isResting && _clear.isResting) _stop();
    // The page may have moved on under the card.
    schedule();
  }

  void _publish() {
    dockShown.value = _rise.value.clamp(0.0, 1.0);
    clearance.value = _clear.value.clamp(0.0, 1.0);
  }
}

class _Frame extends ChangeNotifier {
  void next() => notifyListeners();
}

/// The card on its way. Its leading edge runs ahead of the trailing one, so
/// it stretches over the rows it passes.
class _Flight {
  _Flight({
    required this.from,
    required this.fromLook,
    required this.fromFill,
    required this.to,
    required this.was,
    required this.topInset,
    required this.theme,
  }) : rect = from,
       look = fromLook;

  final Rect from;
  final double fromLook;
  final Color? fromFill;
  final double topInset;

  /// The colours of the page whose row it leaves or lands in.
  final ThemeData? theme;

  /// The song the card leaves, drawn until the next one takes over.
  final MediaItem? was;

  /// The row it lands on, or null for the floating card.
  RowPlayerRowState? to;

  Rect rect;

  /// 0 as a row draws the player, 1 as the floating card does.
  double look;
  Color? fill;
  bool down = true;

  final _lead = StageSpring(0, stiffness: 330, damping: .86)..target = 1;
  final _trail = StageSpring(0, stiffness: 140, damping: .9)..target = 1;
  bool _far = false;

  double get progress => _lead.value.clamp(0.0, 1.0);

  bool get done => _lead.isResting && (_trail.isResting || !_far);

  void step(double seconds) {
    _lead.step(seconds);
    _trail.step(seconds);
  }

  void aim(Rect target) {
    down = target.center.dy >= from.center.dy;
    _far = (target.center.dy - from.center.dy).abs() > target.height;
    final lead = _lead.value;
    final trail = _far ? _trail.value : lead;
    rect = Rect.fromLTRB(
      mix(from.left, target.left, lead),
      mix(from.top, target.top, down ? trail : lead),
      mix(from.right, target.right, lead),
      mix(from.bottom, target.bottom, down ? lead : trail),
    );
    look = mix(fromLook, to == null ? 1 : 0, progress);
  }
}

/// Draws [child] in the colours it has in its row: those of [item]'s cover,
/// or of the page for a song without one.
Widget _pageColors(ThemeData? page, MediaItem item, Widget child) {
  final themed = PlayerArtworkTheme(
    artUri: item.artUri?.toString(),
    animates: false,
    child: child,
  );
  return page == null ? themed : Theme(data: page, child: themed);
}

class _FlightCard extends ConsumerStatefulWidget {
  const _FlightCard({
    required this.flight,
    required this.dock,
    required this.frame,
  });

  final _Flight flight;
  final RowPlayerDock dock;

  /// Tells of every step of [flight].
  final Listenable frame;

  @override
  ConsumerState<_FlightCard> createState() => _FlightCardState();
}

/// Builds what the card shows once per flight. A frame only moves, clips and
/// fades it, and lays the song's title out anew.
class _FlightCardState extends ConsumerState<_FlightCard> {
  MediaItem? _item;

  /// The floating card may take a new song over only later in this frame.
  void _follow(MediaItem item) {
    if (identical(item, _item)) return;
    final changes = _item != null;
    _item = item;
    if (!changes) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(currentMediaItemProvider).value;
    if (item == null) return const SizedBox.shrink();
    _follow(item);
    final flight = widget.flight;
    final app = Theme.of(context).colorScheme;
    final blur = ref.watch(backdropBlurEnabledProvider);
    final docked = blur
        ? app.surfaceContainerHigh.withValues(
            alpha: FloatingChromeSurface.frostedOpacity,
          )
        : app.surfaceContainerHigh;
    return Positioned.fill(
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: ClipRect(
            clipper: _UnderBar(flight.topInset),
            child: ListenableBuilder(
              listenable: widget.frame,
              builder: (_, child) => Stack(
                children: [
                  Positioned.fromRect(rect: flight.rect, child: child!),
                ],
              ),
              child: _pageColors(
                flight.theme,
                item,
                Builder(
                  builder: (context) =>
                      _face(context, item, docked: docked, blur: blur),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _face(
    BuildContext context,
    MediaItem item, {
    required Color docked,
    required bool blur,
  }) {
    final flight = widget.flight;
    final dock = widget.dock;
    final scheme = Theme.of(context).colorScheme;
    final rowHeight = rowPlayerHeight(
      context,
      spoken: mediaKindOf(item).isSpoken,
    );
    final last = flight.was == null ? null : RowPlayerFace(item: flight.was!);
    final controls = PlayerMorphCopy(
      held: false,
      fading: 1,
      child: Theme(
        data: Theme.of(dock.context),
        child: Builder(builder: dock.buildCopy),
      ),
    );
    var song = RowPlayerFace(item: item);

    return ListenableBuilder(
      listenable: widget.frame,
      builder: (context, _) {
        final look = flight.look;
        final card = dock.restingCard;
        final titles = look == 0 ? null : dock.restingTitles;
        final height = math.min(
          flight.rect.height,
          mix(rowHeight, card?.height ?? rowHeight, look),
        );
        // The card is as tall as its way for a moment. What it shows stays
        // at the edge that leads.
        Widget held(
          String part, {
          bool leading = true,
          required double opacity,
          required Widget child,
        }) => Positioned(
          key: ValueKey(part),
          left: 0,
          right: 0,
          top: flight.down == leading ? null : 0,
          bottom: flight.down == leading ? 0 : null,
          height: height,
          child: Opacity(opacity: opacity, child: child),
        );

        final fill = Color.lerp(
          flight.fromFill ??
              (flight.fromLook == 1 ? docked : scheme.primaryContainer),
          flight.to == null ? docked : scheme.primaryContainer,
          flight.progress,
        )!;
        flight.fill = fill;
        final arrives = last == null ? 1.0 : segment(flight.progress, .2, .7);
        final places = card == null || titles == null
            ? null
            : titles.shift(-card.topLeft);
        final width = look == 0 ? null : card?.width;
        // From row to row the same face only moves.
        if (look != song.look ||
            places != song.dockTitles ||
            width != song.dockWidth) {
          song = RowPlayerFace(
            item: item,
            look: look,
            dockTitles: places,
            dockWidth: width,
          );
        }
        final face = ColoredBox(
          color: fill,
          child: Stack(
            children: [
              if (last != null && arrives < 1)
                held(
                  'last',
                  leading: false,
                  opacity: 1 - segment(flight.progress, 0, .35),
                  child: last,
                ),
              held('song', opacity: arrives, child: song),
              if (look > .4)
                held(
                  'controls',
                  opacity: segment(look, .4, 1),
                  child: controls,
                ),
            ],
          ),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(
            mix(rowPlayerRadius, floatingCardRadius, look),
          ),
          child: blur && fill.a < 1
              ? BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: FloatingChromeSurface.blurSigma,
                    sigmaY: FloatingChromeSurface.blurSigma,
                  ),
                  child: face,
                )
              : face,
        );
      },
    );
  }
}

class _UnderBar extends CustomClipper<Rect> {
  const _UnderBar(this.top);

  final double top;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, top, size.width, size.height);

  @override
  bool shouldReclip(_UnderBar oldClipper) => top != oldClipper.top;
}

/// Song rows without flying covers of their own. A route skips them when it
/// looks for Heroes, except while one holds the player of a tablet.
class RowPlayerHeroes extends StatelessWidget {
  const RowPlayerHeroes({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final flies = !playerMorphsParts(context);
    return ValueListenableBuilder(
      valueListenable: RowPlayer.instance.holder,
      builder: (_, holder, child) =>
          HeroMode(enabled: flies && holder != null, child: child!),
      child: child,
    );
  }
}

/// Lets the song rows under it hold the player, on a phone held upright and
/// on a tablet.
class RowPlayerScope extends ConsumerStatefulWidget {
  const RowPlayerScope({super.key, this.enabled = true, required this.child});

  /// False while rows are picked, when the player goes back to its card.
  final bool enabled;

  final Widget child;

  /// Whether a row under [context] holds the player while its song plays, or
  /// null on a page whose rows never do.
  static bool? maybeOf(BuildContext context) => _dataOf(context)?.on;

  static _RowPlayerScopeData? _dataOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RowPlayerScopeData>();

  @override
  ConsumerState<RowPlayerScope> createState() => _RowPlayerScopeState();
}

class _RowPlayerScopeState extends ConsumerState<RowPlayerScope> {
  bool? _on;

  @override
  Widget build(BuildContext context) {
    final holds =
        !context.isMornye &&
        !isDesktopPlatform &&
        (playerMorphsParts(context) || wideCollection(context));
    // The floating card names the device a song plays on; a row cannot.
    final on =
        widget.enabled &&
        holds &&
        ref.watch(playerUiEnabledProvider) &&
        ref.watch(
          activeRemotePlaybackProvider.select((remote) => remote == null),
        );
    if (_on != null && _on != on) RowPlayer.instance.settleInPlace();
    _on = on;
    return _RowPlayerScopeData(
      on: on,
      topInset: MediaQuery.paddingOf(context).top + kToolbarHeight,
      child: widget.child,
    );
  }
}

class _RowPlayerScopeData extends InheritedWidget {
  const _RowPlayerScopeData({
    required this.on,
    required this.topInset,
    required super.child,
  });

  final bool on;

  /// Where the page's collapsed bar ends.
  final double topInset;

  @override
  bool updateShouldNotify(_RowPlayerScopeData oldWidget) =>
      on != oldWidget.on || topInset != oldWidget.topInset;
}

/// One row of a list under a [RowPlayerScope]: [child], or the player while
/// the row's song plays. The rows around it make room as it grows.
class RowPlayerSlot extends StatefulWidget {
  const RowPlayerSlot({
    super.key,
    required this.active,
    required this.margin,
    required this.restColor,
    required this.restRadius,
    this.onLongPress,
    this.spoken = false,
    required this.child,
  });

  final bool active;

  /// The row is an episode's or a chapter's, whose player is taller.
  final bool spoken;
  final EdgeInsets margin;

  /// The fill and corners of [child], which the player grows out of.
  final Color restColor;
  final BorderRadius restRadius;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  State<RowPlayerSlot> createState() => _RowPlayerSlotState();
}

class _RowPlayerSlotState extends State<RowPlayerSlot>
    with SingleTickerProviderStateMixin {
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 330,
    ratio: 0.9,
  );

  /// Made by the first change: most rows never play while they are shown.
  AnimationController? _open;
  double? _rest;

  /// The player stays drawn until the card has left this row.
  bool _lingers = false;

  /// Playback ended here: the player goes back into its row.
  bool _ends = false;

  /// The row as it was before its song played, which the player covers.
  Widget? _before;

  @override
  void didUpdateWidget(RowPlayerSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (widget.active) {
      _lingers = false;
      _ends = false;
      if ((_open?.value ?? 0) == 0) {
        final box = context.findRenderObject();
        _rest = box is RenderBox && box.hasSize ? box.size.height : null;
      }
      _before = oldWidget.child;
      _move();
    } else {
      _lingers = true;
      _before = null;
    }
  }

  void _release() {
    if (!mounted || !_lingers) return;
    setState(() {
      _lingers = false;
      _ends = RowPlayer.instance._over;
    });
    _move();
  }

  void _move() {
    final to = widget.active ? 1.0 : 0.0;
    final open = _open ??= AnimationController.unbounded(
      vsync: this,
      value: 1 - to,
    );
    if (_rest == null || MediaQuery.disableAnimationsOf(context)) {
      open.value = to;
      return;
    }
    open.animateWith(
      SpringSimulation(
        MotionPace.spring(_spring),
        open.value,
        to,
        open.velocity,
        snapToEnd: true,
      ),
    );
  }

  @override
  void dispose() {
    _open?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final open = _open;
    if (open == null) return _slot(context, widget.active ? 1 : 0);
    return AnimatedBuilder(
      animation: open,
      builder: (context, _) => _slot(context, open.value),
    );
  }

  Widget _slot(BuildContext context, double open) {
    final plays = widget.active || _lingers;
    if (!plays && open == 0) return widget.child;
    final full =
        rowPlayerHeight(context, spoken: widget.spoken) +
        widget.margin.vertical;
    final player = plays || _ends;
    // The row and the player dissolve into each other in one place.
    final row = player ? 1 - segment(open, 0, .5) : 1.0;
    return SizedBox(
      height: math.max(0, mix(_rest ?? full, full, open)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (player)
            Padding(
              key: const ValueKey('player'),
              padding: widget.margin,
              child: RowPlayerRow(
                leaving: !widget.active,
                onReleased: _release,
                onLongPress: widget.onLongPress,
                arrived: _rest == null ? 1 : open.clamp(0.0, 1.0),
                restColor: widget.restColor,
                restRadius: widget.restRadius,
              ),
            ),
          if (row > 0)
            IgnorePointer(
              key: const ValueKey('row'),
              ignoring: plays,
              child: ExcludeSemantics(
                excluding: plays,
                child: Opacity(
                  opacity: row,
                  child: OverflowBox(
                    minHeight: 0,
                    maxHeight: double.infinity,
                    child: HeroMode(
                      enabled: !player,
                      child: plays ? _before ?? widget.child : widget.child,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The player as a song row draws it.
class RowPlayerRow extends ConsumerStatefulWidget {
  const RowPlayerRow({
    super.key,
    required this.leaving,
    required this.onReleased,
    required this.onLongPress,
    required this.arrived,
    required this.restColor,
    required this.restRadius,
  });

  /// The song has moved on and the card is about to leave.
  final bool leaving;

  /// Called once the card has left.
  final VoidCallback onReleased;

  final VoidCallback? onLongPress;

  /// How far the row has grown into the player.
  final double arrived;
  final Color restColor;
  final BorderRadius restRadius;

  @override
  ConsumerState<RowPlayerRow> createState() => RowPlayerRowState();
}

class RowPlayerRowState extends ConsumerState<RowPlayerRow> {
  final _coverKey = GlobalKey();
  final _titleKey = GlobalKey();

  /// False while the card is on its way or behind the floating one. A row
  /// that follows another waits for the card to come from there.
  late final shown = ValueNotifier(RowPlayer.instance.holder.value == null);

  /// Where this row was last seen.
  Rect? lastBounds;

  /// The song it draws, kept while the card leaves for the next one.
  MediaItem? item;
  Color? fill;
  double topInset = 0;

  /// The colours around the row, which the card keeps outside of the page.
  ThemeData? theme;

  ScrollPosition? _position;
  ModalRoute<Object?>? _route;

  @override
  void initState() {
    super.initState();
    RowPlayer.instance._attach(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    topInset = RowPlayerScope._dataOf(context)?.topInset ?? topInset;
    // Hidden tabs stop ticking, which gives the player back to its card.
    TickerMode.valuesOf(context);
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(RowPlayer.instance.schedule);
      _position = position?..addListener(RowPlayer.instance.schedule);
    }
    final route = ModalRoute.of(context);
    if (route != _route) {
      _followRoute(false);
      _route = route;
      _followRoute(true);
    }
    RowPlayer.instance.schedule();
  }

  void _followRoute(bool follow) {
    for (final animation in [_route?.animation, _route?.secondaryAnimation]) {
      follow
          ? animation?.addStatusListener(_onRoute)
          : animation?.removeStatusListener(_onRoute);
    }
  }

  void _onRoute(AnimationStatus _) => RowPlayer.instance.schedule();

  @override
  void didUpdateWidget(RowPlayerRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.leaving != widget.leaving) RowPlayer.instance.schedule();
  }

  @override
  void dispose() {
    _position?.removeListener(RowPlayer.instance.schedule);
    _followRoute(false);
    RowPlayer.instance._detach(this);
    shown.dispose();
    super.dispose();
  }

  /// Whether the row's page is the one in view and at rest.
  bool get settled {
    if (!mounted) return _wasSettled;
    final route = _route;
    return _wasSettled =
        TickerMode.getValuesNotifier(context).value.enabled &&
        (route == null ||
            route.isActive &&
                (route.animation?.isCompleted ?? true) &&
                (route.secondaryAnimation?.isDismissed ?? true));
  }

  bool _wasSettled = false;

  /// Null once a jump has taken the row off the list.
  Rect? bounds(RenderObject root) => mounted ? _boundsOf(context, root) : null;

  Rect? _boundsOf(BuildContext? context, RenderObject root) {
    if (!mounted || context == null) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(root),
      Offset.zero & box.size,
    );
  }

  /// Where the full player grows from and lands while this row holds it.
  RowPlayerCard? card(RenderObject root) {
    final surface = bounds(root);
    final artwork = _boundsOf(_coverKey.currentContext, root);
    final fill = this.fill;
    if (surface == null || artwork == null || fill == null) return null;
    return (
      surface: surface,
      artwork: artwork,
      title: _title(root),
      look: (
        radius: rowPlayerRadius,
        fill: fill,
        coverRadius: artwork.width / 2,
      ),
    );
  }

  MiniPlayerTitle? _title(RenderObject root) {
    final bounds = _boundsOf(_titleKey.currentContext, root);
    if (bounds == null) return null;
    final fontSize = MediaQuery.textScalerOf(
      context,
    ).scale(rowPlayerTitleStyle(Theme.of(context).textTheme).fontSize!);
    RenderParagraph? line;
    void visit(RenderObject node) {
      if (line != null) return;
      node is RenderParagraph ? line = node : node.visitChildren(visit);
    }

    visit(_titleKey.currentContext!.findRenderObject()!);
    final baseline = line == null || !line!.hasSize
        ? null
        : line!.getDryBaseline(line!.constraints, TextBaseline.alphabetic);
    return (
      bounds: bounds,
      fontSize: fontSize,
      baseline: baseline == null
          ? fontSize
          : MatrixUtils.transformPoint(
                  line!.getTransformTo(root),
                  Offset(0, baseline),
                ).dy -
                bounds.top,
      // A row in a list has no artist line.
      artist: null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(currentMediaItemProvider).value;
    if (!widget.leaving && live != null) this.item = live;
    final item = this.item;
    if (item == null) return const SizedBox.expand();
    final scheme = Theme.of(context).colorScheme;
    if (!widget.leaving || fill == null) {
      fill = scheme.primaryContainer;
      theme = Theme.of(context);
    }
    final arrived = widget.arrived;
    final card = ExpressivePressable.builder(
      tapBounce: false,
      builder: (context, onHighlightChanged) => Material(
        color: Color.lerp(widget.restColor, fill, segment(arrived, 0, .6)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(rowPlayerRadius),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => RowPlayer.instance._dock?.openPlayer(),
          onLongPress: widget.onLongPress,
          onHighlightChanged: onHighlightChanged,
          child: Opacity(
            opacity: segment(arrived, .2, .8),
            child: ValueListenableBuilder(
              valueListenable: RowPlayer.instance.holder,
              builder: (context, holder, child) => HeroMode(
                enabled: holder == this,
                child: TickerMode(enabled: holder == this, child: child!),
              ),
              child: RowPlayerFace(
                item: item,
                live: !widget.leaving,
                coverKey: _coverKey,
                titleKey: _titleKey,
                // A phone's player grows part by part instead.
                coverFlies: !playerMorphsParts(context),
              ),
            ),
          ),
        ),
      ),
    );
    return ValueListenableBuilder(
      valueListenable: shown,
      child: card,
      builder: (context, shown, card) {
        final player = IgnorePointer(
          ignoring: !shown,
          child: ExcludeSemantics(
            excluding: !shown,
            child: Opacity(
              opacity: shown ? 1 : 0,
              child: TickerMode(enabled: shown, child: card!),
            ),
          ),
        );
        // The list shows no hole until the card is there.
        return DecoratedBox(
          decoration: shown
              ? const BoxDecoration()
              : BoxDecoration(
                  color: widget.restColor.withValues(
                    alpha: widget.restColor.a * (1 - arrived),
                  ),
                  borderRadius: widget.restRadius,
                ),
          child: player,
        );
      },
    );
  }
}

/// What the full player's surface shows as it leaves the player's place and
/// as it lands there: [child] over the floating card, or the row's player.
class RowPlayerHandover extends ConsumerWidget {
  const RowPlayerHandover({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ValueListenableBuilder(
    valueListenable: RowPlayer.instance.holder,
    child: child,
    builder: (context, row, child) {
      final item = ref.watch(currentMediaItemProvider).value;
      if (row == null || item == null) return child!;
      return _pageColors(
        row.theme,
        item,
        Material(
          type: MaterialType.transparency,
          child: RowPlayerFace(
            item: item,
            showsCover: playerMorphsParts(context),
          ),
        ),
      );
    },
  );
}

/// The floating card in its slot, which it leaves while a row holds the
/// player and rises back into from behind the navigation bar.
class RowPlayerDockSlot extends StatelessWidget {
  const RowPlayerDockSlot({
    super.key,
    required this.besideBar,
    required this.child,
  });

  /// Whether the card shares a row with the bar, which then moves it.
  final bool besideBar;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: RowPlayer.instance.dockShown,
    child: child,
    builder: (context, shown, child) => IgnorePointer(
      ignoring: shown < 1,
      child: ExcludeSemantics(
        excluding: shown == 0,
        child: ClipRect(
          clipBehavior: shown < 1 && !besideBar ? Clip.hardEdge : Clip.none,
          child: FractionalTranslation(
            translation: Offset(0, besideBar ? 0 : 1 - shown),
            child: Opacity(
              opacity: besideBar ? 1 : (shown / 0.3).clamp(0.0, 1.0),
              child: TickerMode(enabled: shown > 0, child: child!),
            ),
          ),
        ),
      ),
    ),
  );
}
