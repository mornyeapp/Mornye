import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/home_stage/cover_kick.dart';
import 'package:mornye/widgets/home_stage/page_fold.dart'
    show FoldCover, FoldPart;
import 'package:mornye/widgets/home_stage/stage_layout.dart';
import 'package:mornye/widgets/home_stage/stage_songs.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/motion/rolling_line.dart';
import 'package:mornye/widgets/progress_wave.dart';

/// Where a pick's song stands: the one on air, or a saved session's.
@immutable
class StageNow {
  const StageNow({
    required this.duration,
    required this.playing,
    this.song,
    this.artist,
    this.at,
  });

  /// The song on air, said in place of the pick's own details.
  final String? song;
  final String? artist;
  final Duration duration;
  final bool playing;

  /// A place that stands still; null follows the player.
  final Duration? at;
}

/// What the stage's one button does where that is not Play or Pause.
@immutable
class StageAction {
  const StageAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onColor,
    this.progress,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color onColor;

  /// How far what it asked for has come in: the button fills with it.
  final double? progress;
}

/// The place of a picture that draws its own face.
class StageView {
  const StageView._(this._slot, this._stage);

  final _Slot _slot;
  final _Stage _stage;

  /// Tells of every move of the stage.
  Listenable get moves => _stage;

  StageForm get form => _stage.form;

  /// The width of the large picture, which a face is laid out at.
  double get frontWidth => _stage.frontWidth;

  /// How much of the picture is seen now, from its leading edge.
  double get width => math.max(0, _slot.width.value);

  /// 1 for the large picture, 0 for a strip.
  double get front => _slot.front.value.clamp(0.0, 1.0);

  double get hover => _slot.hover.value;

  /// Goes on the square a cover may fly from.
  GlobalKey get lift => _slot.lift;
}

/// One picture of the stage: something to play.
@immutable
class StagePick {
  const StagePick({
    required this.id,
    required this.title,
    required this.details,
    required this.covers,
    required this.onOpen,
    required this.onPlay,
    this.tint,
    this.heart = false,
    this.loading = false,
    this.now,
    this.songs,
    this.onMenu,
    this.face,
    this.action,
  });

  final String id;
  final String title;
  final String details;

  /// One cover shown whole, or those of a few of its songs as soft shapes.
  final List<StageCover> covers;

  /// The cover it takes its colours from.
  final String? tint;

  /// Its shapes and Play are hearts.
  final bool heart;
  final bool loading;

  /// Set while the player is on it.
  final StageNow? now;

  /// Its songs, named beside its covers where the stage has the room.
  final StageSongs? songs;
  final VoidCallback onOpen;

  /// Plays it, or pauses it while it plays.
  final ValueChanged<StageLift> onPlay;

  /// Opens its menu at a place on the screen, or at the picture itself.
  final void Function(BuildContext context, Offset? position)? onMenu;

  /// Draws the picture and its words in place of the stage.
  final Widget Function(BuildContext context, StageView view)? face;

  /// What its button does when that is not Play.
  final StageAction? action;

  bool get playing => now?.playing ?? false;

  /// Shows its one cover to the edges.
  bool get whole => covers.length == 1 && !heart;
}

/// What Home offers first: one large picture with the next ones beside it as
/// strips, and one Play for whichever is in front. A swipe, a click or an
/// arrow key turns to another picture; Play stays where it is.
class HomeStage extends StatefulWidget {
  const HomeStage({
    super.key,
    required this.picks,
    this.onFront,
    this.formOf = StageForm.of,
  });

  final List<StagePick> picks;

  /// Another picture has settled in front.
  final ValueChanged<StagePick>? onFront;

  /// How the stage divides a width.
  final StageForm Function(double width, {double textScale}) formOf;

  /// How tall the stage is on a page [width] wide, with what Play hangs out
  /// of it.
  static double heightFor(BuildContext context, double width) {
    final form = StageForm.of(width, textScale: _textScaleOf(context));
    return form.height + _hangOf(form);
  }

  static double _hangOf(StageForm form) => form.playRadius * 0.24;

  static double _textScaleOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) / 16;

  @override
  State<HomeStage> createState() => _HomeStageState();
}

/// An angle that follows the shared turn only while its picture plays, and
/// stays where it was otherwise.
class _HeldTurn {
  double _held = 0;
  double? _since;

  bool get moving => _since != null;

  double get angle {
    final since = _since;
    final turned = since == null
        ? _held
        : _held + (PlayingPhase.turn.value - since) % 1;
    return turned * math.pi * 2;
  }

  void follow(bool turns) {
    if (turns == (_since != null)) return;
    if (turns) {
      _since = PlayingPhase.turn.value;
    } else {
      _held = angle / (math.pi * 2) % 1;
      _since = null;
    }
  }
}

/// One picture on the stage, and how it moves.
class _Slot {
  _Slot(this.pick);

  StagePick pick;

  /// No longer among the picks: it closes where it stood.
  bool gone = false;

  final start = StageSpring(0, stiffness: 230, damping: 0.84);
  final width = StageSpring(0, stiffness: 230, damping: 0.84);
  final front = StageSpring(0, stiffness: 230, damping: 0.84);
  final hover = StageSpring(0, stiffness: 420, damping: 0.9);
  final press = StageSpring(0, stiffness: 420, damping: 0.75);
  final turn = _HeldTurn();

  /// How far each cover comes forward while the pointer is on its song.
  final called = [
    for (final _ in stagePieces) StageSpring(0, stiffness: 420, damping: 0.55),
  ];

  /// The square a cover flies from.
  final lift = GlobalKey();

  late final place = [start, width, front];
}

class _Stage extends ChangeNotifier {
  List<_Slot> slots = const [];
  List<_Slot> live = const [];
  double width = 0;
  late StageForm form;

  /// The large picture's trailing edge, which Play hangs from.
  final play = StageSpring(0, stiffness: 230, damping: 0.84);

  /// How far the notch around Play is open.
  final notch = StageSpring(1, stiffness: 320, damping: 0.8);
  final shape = ShapeMorph(SoftShape.cookie9, stiffness: 260, damping: 0.62);
  final playTurn = _HeldTurn();

  double get frontWidth => form.frontWidth(width, live.length);

  double get playX => play.value - form.playInset;

  double get notchRadius => (form.playRadius + 8) * notch.value.clamp(0.0, 1.0);

  /// Keep the proportions of an unfinished turn as the pane changes size.
  /// The next aim sets the new targets, including any new strip widths.
  void resizeTurn(double nextWidth) {
    final ratio = nextWidth / width;
    void resize(StageSpring spring) {
      spring.value *= ratio;
      spring.velocity *= ratio;
    }

    for (final slot in slots) {
      resize(slot.start);
      resize(slot.width);
    }
    resize(play);
  }

  void changed() => notifyListeners();
}

class _HomeStageState extends State<HomeStage>
    with SingleTickerProviderStateMixin {
  /// A flick this fast turns to the next picture by itself.
  static const _flick = 1400.0;

  /// How long a picture stands in front before the page follows it.
  static const _settling = 0.28;

  /// Where the page keeps the picture the person turned to, for a stage that
  /// scrolls out of view and comes back.
  static const _place = 'home-stage';

  final _stage = _Stage();
  late final Ticker _ticker = createTicker(_tick);
  final _focus = FocusNode(debugLabel: 'HomeStage');
  Duration _last = Duration.zero;

  /// The id of the picture in front.
  String? _front;

  /// The person has turned to it; until then the first pick leads.
  bool _turned = false;

  /// The place a finger holds the stage at, between two pictures.
  double? _drag;
  int _dragFrom = 0;

  /// The pictures have caught up with the finger.
  bool _caught = false;
  String? _hovered;
  bool _ringed = false;
  double _since = 0;
  String? _told;
  double _wheel = 0;
  Duration _wheelAt = Duration.zero;

  /// The pictures built: the ones seen and those next to them.
  List<_Slot> _built = const [];
  bool _moving = false;

  /// The fingers and pointers down on the stage.
  int _held = 0;

  double get _direction =>
      Directionality.of(context) == TextDirection.ltr ? 1 : -1;

  List<_Slot> get _live => _stage.live;

  int _indexOfFront(List<_Slot> live) =>
      math.max(0, live.indexWhere((slot) => slot.pick.id == _front));

  /// The picture Play plays: the one nearest to the front.
  _Slot? get _nearest {
    final live = _live;
    if (live.isEmpty) return null;
    final at = _drag?.round() ?? _indexOfFront(live);
    return live[at.clamp(0, live.length - 1)];
  }

  @override
  void initState() {
    super.initState();
    final left = PageStorage.maybeOf(
      context,
    )?.readState(context, identifier: _place);
    if (widget.picks.any((pick) => pick.id == left)) {
      _front = left as String;
      _turned = true;
    }
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MaterialMotionScope.reduced(context) && _ticker.isActive) {
      _step(double.infinity, rebuilding: true);
    }
  }

  /// The page left under a finger.
  void _dropDrag() {
    if (_drag == null) return;
    _drag = null;
    _caught = false;
    _aim(snap: true);
  }

  @override
  void didUpdateWidget(HomeStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.picks, widget.picks)) return;
    final before = _live;
    // A progress report or a cover colour can change every pick's data,
    // while the pictures keep their order and their springs.
    if (before.length == widget.picks.length) {
      var i = 0;
      while (i < before.length && before[i].pick.id == widget.picks[i].id) {
        i++;
      }
      if (i == before.length) {
        for (var j = 0; j < before.length; j++) {
          before[j].pick = widget.picks[j];
        }
        return;
      }
    }
    _sync();
    if (!listEquals(before, _live)) {
      _drag = null;
      _caught = false;
      _aim();
      _run(rebuilding: true);
    }
  }

  /// Takes the picks over into slots. A picture that stays keeps its motion.
  void _sync() {
    final slots = _stage.slots;
    final had = {for (final slot in slots) slot.pick.id: slot};
    final live = _live;
    final at = _indexOfFront(live);
    _stage.live = <_Slot>[
      for (final pick in widget.picks)
        (had.remove(pick.id) ?? _Slot(pick))
          ..pick = pick
          ..gone = false,
    ];
    // Only the departing slots differ from the list used for gestures.
    final next = had.isEmpty ? _live : _live.toList();
    for (final (index, slot) in slots.indexed) {
      if (!had.containsKey(slot.pick.id) || slot.width.value < 1) continue;
      next.insert(math.min(index, next.length), slot..gone = true);
    }
    _stage.slots = next;
    for (var i = 1; i < next.length; i++) {
      if (slots.contains(next[i])) continue;
      // A new one opens beside the one before it.
      final before = next[i - 1];
      next[i].start.jump(before.start.value + before.width.value);
    }
    if (widget.picks.isEmpty) return;
    final stays = widget.picks.any((pick) => pick.id == _front);
    if (!_turned) {
      _front = widget.picks.first.id;
    } else if (!stays) {
      _front = widget.picks[math.min(at, widget.picks.length - 1)].id;
    }
    _since = 0;
  }

  /// Turns the shapes of what plays.
  void _follow(_Slot front, {required bool enabled}) {
    var moves = false;
    for (final slot in _stage.slots) {
      final pick = slot.pick;
      final turns =
          enabled &&
          !slot.gone &&
          slot.width.target > 1 &&
          pick.playing &&
          !pick.whole &&
          !pick.heart;
      slot.turn.follow(turns);
      moves |= turns;
    }
    final pick = front.pick;
    final progress = pick.action?.progress;
    final turns =
        enabled &&
        !pick.heart &&
        (pick.playing || progress != null && progress < 1);
    _stage.playTurn.follow(turns);
    _move(moves || turns);
  }

  void _move(bool moves) {
    if (_moving == moves) return;
    _moving = moves;
    moves
        ? PlayingPhase.retain(wave: false)
        : PlayingPhase.release(wave: false);
  }

  void _aim({bool snap = false}) {
    final live = _live;
    if (live.isEmpty || _stage.width <= 0) return;
    final form = _stage.form;
    final drag = _drag;
    final along = drag ?? _indexOfFront(live).toDouble();
    final places = form.places(
      along,
      live.length,
      _stage.width,
      hovered: drag == null
          ? live.indexWhere((slot) => slot.pick.id == _hovered)
          : -1,
    );
    var next = _stage.width;
    for (var i = _stage.slots.length - 1, j = live.length - 1; i >= 0; i--) {
      final slot = _stage.slots[i];
      if (slot.gone) {
        slot
          ..start.target = next
          ..width.target = 0
          ..front.target = 0;
        continue;
      }
      final place = places[j--];
      next = place.start;
      slot
        ..start.target = place.start
        ..width.target = place.width
        ..front.target = place.front;
    }
    final nearest = _nearest!;
    for (final slot in _stage.slots) {
      final lit = slot.pick.id == _hovered || (_ringed && slot == nearest);
      slot.hover.target = lit ? 1 : 0;
      if (slot != nearest) {
        for (final spring in slot.called) {
          spring.target = 0;
        }
      }
      if (snap || _caught) {
        for (final spring in slot.place) {
          spring.jump(spring.target);
        }
      }
    }
    _stage.play.target = form.frontEnd(along, live.length, _stage.width);
    if (snap || _caught) _stage.play.jump(_stage.play.target);
    _stage.notch.target = drag == null
        ? 1
        : 1 - math.min(1, (along - along.roundToDouble()).abs() * 5);
    if (snap) _stage.notch.jump(_stage.notch.target);
    _stage.shape.to(nearest.pick.heart ? SoftShape.heart : SoftShape.cookie9);
    if (snap) _stage.shape.step(double.infinity);
  }

  void _tick(Duration elapsed) {
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _step(seconds.clamp(0, 0.05) / MotionPace.timeScale);
  }

  void _step(double seconds, {bool rebuilding = false}) {
    var rests = true;
    final drags = _drag != null;
    final share = drags && !_caught ? 1 - math.exp(-28 * seconds) : 1.0;
    for (final slot in _stage.slots) {
      if (drags && !_caught) {
        // The pictures reach the finger in a few frames, from wherever a
        // turn it caught had them.
        for (final spring in slot.place) {
          final to = spring.target;
          spring
            ..value = mix(spring.value, to, share)
            ..velocity = 0;
          if ((spring.value - to).abs() > 0.4) rests = false;
        }
      } else {
        slot
          ..start.step(seconds)
          ..width.step(seconds)
          ..front.step(seconds);
        rests &=
            slot.start.isResting &&
            slot.width.isResting &&
            slot.front.isResting;
      }
      slot
        ..hover.step(seconds)
        ..press.step(seconds);
      rests &= slot.hover.isResting && slot.press.isResting;
      for (final spring in slot.called) {
        spring.step(seconds);
        rests &= spring.isResting;
      }
    }
    if (drags && rests) _caught = true;
    _stage.play.step(seconds);
    _stage.notch.step(seconds);
    _stage.shape.step(seconds);
    rests &=
        _stage.play.isResting &&
        _stage.notch.isResting &&
        _stage.shape.isResting;
    if (_stage.slots.length != _live.length) {
      _stage.slots.removeWhere((slot) => slot.gone && slot.width.value <= 0.5);
    }
    _since += seconds;
    // A build already recomputes the window and tells the page afterwards.
    if (!rebuilding) {
      if (!drags && _since > _settling) _tell();
      if (!listEquals(_window(), _built)) setState(() {});
    }
    _stage.changed();
    if (rests && (rebuilding || drags || _told == _front)) _ticker.stop();
  }

  void _run({bool rebuilding = false}) {
    if (MaterialMotionScope.reduced(context)) {
      _step(double.infinity, rebuilding: rebuilding);
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tell() {
    if (_told == _front) return;
    _told = _front;
    final pick = widget.picks.where((pick) => pick.id == _front).firstOrNull;
    if (pick != null) widget.onFront?.call(pick);
  }

  List<_Slot> _window() {
    final live = _live;
    if (live.isEmpty || _stage.width <= 0) return _stage.slots;
    final along = _drag ?? _indexOfFront(live).toDouble();
    final (first, _) = _stage.form.window(along.floor(), live.length);
    final (_, last) = _stage.form.window(
      math.min(along.ceil(), live.length - 1),
      live.length,
    );
    // Reuse the built list throughout a turn until a picture joins or leaves.
    List<_Slot>? changed;
    var index = 0;
    var count = 0;
    for (final slot in _stage.slots) {
      if (!slot.gone) {
        final near = index >= first - 1 && index <= last + 1;
        index++;
        if (!near && slot.width.value <= 0.5) continue;
      }
      if (changed == null &&
          (count == _built.length || _built[count] != slot)) {
        changed = _built.sublist(0, count);
      }
      changed?.add(slot);
      count++;
    }
    return changed ??
        (count == _built.length ? _built : _built.sublist(0, count));
  }

  void _tock() {
    if (!isDesktopPlatform) HapticFeedback.selectionClick();
  }

  void _turnTo(String id) {
    if (id == _front && _drag == null) return;
    if (id != _front) {
      _stage.notch.value = 0.2;
      _tock();
    }
    _drag = null;
    _caught = false;
    _since = 0;
    setState(() => _front = id);
    _stay(id);
    _aim();
    _run();
  }

  /// Keeps [id] in front, whatever picks come before it later.
  void _stay(String id) {
    _turned = true;
    PageStorage.maybeOf(context)?.writeState(context, id, identifier: _place);
  }

  void _turnBy(int step) {
    final live = _live;
    final to = _indexOfFront(live) + step;
    if (to < 0 || to >= live.length) return;
    // A song with the focus goes with its picture; the arrows go on.
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.findAncestorWidgetOfExactType<StageSongList>() != null) {
      _focus.requestFocus();
    }
    _turnTo(live[to].pick.id);
  }

  double get _perPicture => math.min(_stage.frontWidth + StageForm.gap, 430);

  /// Adjacent pictures trade their share of the front on the same spring
  /// as their edges. Pick up that position even while a turn is settling.
  /// A new pick, a hover or a longer turn can put the edges off this path.
  /// In that case keep the short catch-up instead of snapping them into line.
  double? _positionUnderFinger() {
    final live = _live;
    if (_stage.slots.length != live.length) return null;
    if (_hovered == null &&
        _stage.play.isResting &&
        live.every(
          (slot) =>
              slot.start.isResting &&
              slot.width.isResting &&
              slot.front.isResting,
        )) {
      return _dragFrom.toDouble();
    }
    var along = _dragFrom.toDouble();
    for (var i = 0; i < live.length; i++) {
      along += (i - _dragFrom) * live[i].front.value;
    }
    along = along.clamp(0.0, live.length - 1.0);
    final form = _stage.form;
    final places = form.places(along, live.length, _stage.width);
    for (var i = 0; i < live.length; i++) {
      final place = places[i];
      final slot = live[i];
      if ((slot.start.value - place.start).abs() > .1 ||
          (slot.width.value - place.width).abs() > .1) {
        return null;
      }
    }
    final end = form.frontEnd(along, live.length, _stage.width);
    return (_stage.play.value - end).abs() <= .1 ? along : null;
  }

  void _dragStart(DragStartDetails details) {
    final live = _live;
    if (live.length < 2) return;
    _dragFrom = _indexOfFront(live);
    final along = _positionUnderFinger();
    _caught = along != null;
    setState(() => _drag = along ?? _dragFrom.toDouble());
  }

  void _dragUpdate(DragUpdateDetails details) {
    final drag = _drag;
    if (drag == null) return;
    final was = _nearest;
    _drag = (drag - details.delta.dx * _direction / _perPicture).clamp(
      0.0,
      _live.length - 1.0,
    );
    if (_nearest != was) {
      _tock();
      setState(() {});
    }
    _aim();
    _run();
  }

  void _dragEnd(double velocity) {
    final drag = _drag;
    if (drag == null) return;
    final live = _live;
    final thrown = (velocity * _direction / _flick).clamp(-0.75, 0.75);
    final to = (drag - thrown)
        .round()
        .clamp(_dragFrom - 1, _dragFrom + 1)
        .clamp(0, live.length - 1);
    _turnTo(live[to].pick.id);
  }

  void _cancelDrag() {
    if (_drag == null) return;
    _caught = false;
    setState(() => _drag = null);
    _aim();
    _run();
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final delta = event.scrollDelta;
    if (_live.length < 2 || delta.dx.abs() <= delta.dy.abs()) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (event.timeStamp - _wheelAt < const Duration(milliseconds: 320)) {
        return;
      }
      _wheel += delta.dx * _direction;
      if (_wheel.abs() < 24) return;
      _wheelAt = event.timeStamp;
      _turnBy(_wheel.sign.toInt());
      _wheel = 0;
    });
  }

  void _hover(String id, bool on) {
    final to = on
        ? id
        : _hovered == id
        ? null
        : _hovered;
    if (to == _hovered) return;
    _hovered = to;
    _aim();
    _run();
  }

  void _press(_Slot slot, bool pressed) {
    if (!pressed && slot.press.value < 0.6 && slot.press.target == 1) {
      slot.press.value = 0.6;
    }
    slot.press.target = pressed ? 1 : 0;
    _run();
  }

  void _call(_Slot slot, int? piece) {
    for (final (index, spring) in slot.called.indexed) {
      spring.target = index == piece ? 1 : 0;
    }
    _run();
  }

  void _play(_Slot slot, [StageSong? song]) {
    if (slot.pick.id == _front) _stay(slot.pick.id);
    (song?.onPlay ?? slot.pick.onPlay)((
      source: slot.lift,
      radius: slot.pick.whole ? StageForm.corner : _stage.form.height * 0.3,
      cover: slot.pick.covers.first,
    ));
  }

  @override
  void dispose() {
    _move(false);
    _ticker.dispose();
    _focus.dispose();
    _stage.dispose();
    super.dispose();
  }

  /// What shows of a picture as large as [size], without the words a wide one
  /// has under or beside its cover.
  FoldPart _coverOf(_Slot slot, Size size) {
    final width = slot.width.value.clamp(0.0, size.width);
    var whole = Rect.fromLTWH(0, 0, width, size.height);
    var heart = whole;
    if (width > size.height * 0.6) {
      final over = _stage.form.over;
      final side = math.min(width, size.height * (over ? 0.62 : 1));
      heart = Rect.fromLTWH(over ? (width - side) / 2 : 0, 0, side, side);
      // Play, which hangs out of the front one, goes along with it.
      whole = Rect.fromLTRB(0, 0, width + 6, size.height + 14);
    }
    Rect placed(Rect part) => _direction > 0
        ? part
        : Rect.fromLTRB(
            size.width - part.right,
            part.top,
            size.width - part.left,
            part.bottom,
          );
    return (whole: placed(whole), heart: placed(heart));
  }

  @override
  Widget build(BuildContext context) {
    if (_live.isEmpty) {
      _move(false);
      return const SizedBox.shrink();
    }
    return PlayingInView(
      child: _WhileSeen(
        page: () => TickerMode.getValuesNotifier(this.context),
        onPageLeft: _dropDrag,
        moves: () => _moving || _held > 0,
        builder: (active) => MediaQuery.withClampedTextScaling(
          maxScaleFactor: StageForm.maxTextScale,
          child: LayoutBuilder(
            builder: (context, constraints) => _surface(
              context,
              _measure(context, constraints.maxWidth),
              active: active,
            ),
          ),
        ),
      ),
    );
  }

  StageForm _measure(BuildContext context, double width) {
    final form = widget.formOf(
      width,
      textScale: HomeStage._textScaleOf(context),
    );
    if (width != _stage.width ||
        form.height != _stage.form.height ||
        !listEquals(form.strips, _stage.form.strips) ||
        _told == null) {
      // A press alone also runs the ticker. Keep an actual turn in
      // step, but lay out a new set of strips with its new hit boxes.
      final turning =
          _ticker.isActive &&
          _stage.width > 0 &&
          width > 0 &&
          _stage.form.strips.length == form.strips.length &&
          _stage.slots.any((slot) => !slot.width.isResting);
      if (turning && width != _stage.width) _stage.resizeTurn(width);
      _stage
        ..width = width
        ..form = form;
      _aim(snap: !turning);
    }
    if (_told != _front && !_ticker.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_ticker.isActive && _drag == null) _tell();
      });
    }
    _built = _window();
    return form;
  }

  Widget _surface(
    BuildContext context,
    StageForm form, {
    required bool active,
  }) {
    final l10n = context.l10n;
    final kick = CoverKick.maybeOf(context);
    final front = _nearest!;
    _follow(
      front,
      enabled:
          active &&
          MaterialMotionScope.allows(
            context,
            MaterialMotionTier.high,
            MotionArea.pictures,
          ),
    );
    final pick = front.pick;
    return SizedBox(
      height: form.height + HomeStage._hangOf(form),
      child: Listener(
        onPointerSignal: _onSignal,
        onPointerDown: (_) => _held++,
        onPointerUp: (_) => _held--,
        onPointerPanZoomStart: (_) => _held++,
        onPointerPanZoomEnd: (_) => _held--,
        onPointerCancel: (_) {
          _held--;
          if (_held == 0) _cancelDrag();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          // A computer's pointer clicks; its touch screen and trackpad swipe.
          supportedDevices: isDesktopPlatform
              ? const {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.stylus,
                  PointerDeviceKind.trackpad,
                }
              : null,
          onHorizontalDragStart: active ? _dragStart : null,
          onHorizontalDragUpdate: _dragUpdate,
          onHorizontalDragEnd: (details) =>
              _dragEnd(details.primaryVelocity ?? 0),
          onHorizontalDragCancel: _cancelDrag,
          child: FocusableActionDetector(
            focusNode: _focus,
            onShowFocusHighlight: (ringed) {
              setState(() => _ringed = ringed);
              _aim();
              _run();
            },
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.arrowRight): _TurnIntent(1),
              SingleActivator(LogicalKeyboardKey.arrowLeft): _TurnIntent(-1),
            },
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) => pick.onOpen(),
              ),
              _TurnIntent: CallbackAction<_TurnIntent>(
                onInvoke: (intent) => _turnBy(intent.step * _direction.toInt()),
              ),
            },
            // Pictures come and go at the sides. Play hangs out below, and at
            // the side of a last picture.
            child: ClipRect(
              clipper: SidesClipper(
                sides: form.playRadius - form.playInset + 1,
              ),
              child: Flow(
                clipBehavior: Clip.none,
                delegate: _StageFlow(
                  stage: _stage,
                  slots: _built,
                  direction: _direction,
                ),
                children: [
                  for (final slot in _built)
                    FoldCover(
                      key: ValueKey(slot.pick.id),
                      part: (size) => _coverOf(slot, size),
                      shape: slot.pick.whole
                          ? null
                          : slot.pick.heart
                          ? SoftShape.heart
                          : stagePieces.first.shape,
                      child: _Picture(
                        slot: slot,
                        stage: _stage,
                        kick: kick,
                        ringed: _ringed && slot == front,
                        seen: active && slot.width.target > 1,
                        songs: slot != front || form.over
                            ? null
                            : slot.pick.songs,
                        onSong: (song) {
                          if (active && !slot.gone) _play(slot, song);
                        },
                        onPoint: (piece) => _call(slot, piece),
                        onTap: () => slot == front
                            ? slot.pick.onOpen()
                            : _turnTo(slot.pick.id),
                        onHover: isDesktopPlatform
                            ? (on) => _hover(slot.pick.id, on)
                            : null,
                        onPress: (pressed) => _press(slot, pressed),
                      ),
                    ),
                  _StagePlay(
                    stage: _stage,
                    front: front,
                    label:
                        pick.action?.label ??
                        (pick.playing ? l10n.actionPause : l10n.tooltipPlay),
                    of: pick.title,
                    playing: pick.playing,
                    loading: pick.loading,
                    turns: _stage.playTurn.moving,
                    action: pick.action,
                    onPressed: pick.loading || !active
                        ? null
                        : () => _play(front),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Builds with whether what it builds is seen, and again only where that
/// changes it: a tab that leaves and one that comes back, whose page is not
/// in place at first, keep what they have.
class _WhileSeen extends StatefulWidget {
  const _WhileSeen({
    required this.page,
    required this.onPageLeft,
    required this.moves,
    required this.builder,
  });

  /// The ticker mode of the page around it, without its place on the page.
  final ValueGetter<ValueListenable<TickerModeData>> page;
  final VoidCallback onPageLeft;

  /// Whether something in it has to stop once it is out of sight.
  final ValueGetter<bool> moves;
  final Widget Function(bool seen) builder;

  @override
  State<_WhileSeen> createState() => _WhileSeenState();
}

class _WhileSeenState extends State<_WhileSeen> {
  late ValueListenable<TickerModeData> _page;
  ValueListenable<TickerModeData>? _here;
  Widget? _child;

  /// Whether [_child] was built as seen.
  bool _active = true;

  void _hear() {
    _page = widget.page();
    final here = TickerMode.getValuesNotifier(context);
    if (identical(here, _here)) return;
    _here?.removeListener(_changed);
    _here = here..addListener(_changed);
  }

  void _changed() {
    final seen = _here!.value.enabled;
    final pageLeft = !_page.value.enabled;
    if (pageLeft) widget.onPageLeft();
    if (seen ? !_active : _active && widget.moves()) {
      setState(() => _child = null);
    } else if (!pageLeft) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(_WhileSeen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _child = null;
  }

  @override
  void activate() {
    super.activate();
    // Another place in the tree can have other notifiers.
    _hear();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hear();
  }

  @override
  void dispose() {
    _here?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seen = _here!.value.enabled;
    return ExcludeSemantics(
      excluding: !seen,
      child: _child ??= widget.builder(_active = seen),
    );
  }
}

class _TurnIntent extends Intent {
  const _TurnIntent(this.step);

  /// One to the right, or to the left.
  final int step;
}

class _StageFlow extends FlowDelegate {
  _StageFlow({
    required this.stage,
    required this.slots,
    required this.direction,
  }) : _picture = Size(stage.frontWidth, stage.form.height),
       _button = Size.square(stage.form.playRadius * 2),
       super(repaint: stage);

  final _Stage stage;
  final List<_Slot> slots;
  final double direction;
  // Stage is mutable, so compare the actual sizes used for each layout.
  final Size _picture;
  final Size _button;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(i < slots.length ? _picture : _button);

  @override
  void paintChildren(FlowPaintingContext context) {
    final page = context.size.width;
    final height = stage.form.height;
    for (final (i, slot) in slots.indexed) {
      final width = slot.width.value;
      if (width < 1) continue;
      final box = context.getChildSize(i)!.width;
      final start = slot.start.value;
      final x = direction > 0 ? start : page - start - box;
      final middle = direction > 0 ? width / 2 : box - width / 2;
      final scale = 1 - 0.014 * slot.press.value;
      context.paintChild(
        i,
        transform: Matrix4.identity()
          ..translateByDouble(x + middle, height / 2, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1)
          ..translateByDouble(-middle, -height / 2, 0, 1),
      );
    }
    final radius = stage.form.playRadius;
    final scale = mix(0.84, 1, stage.notch.value.clamp(0.0, 1.2));
    final x = direction > 0 ? stage.playX : page - stage.playX;
    context.paintChild(
      slots.length,
      transform: Matrix4.identity()
        ..translateByDouble(x, stage.form.playTop, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-radius, -radius, 0, 1),
    );
  }

  @override
  bool shouldRepaint(_StageFlow oldDelegate) => true;

  @override
  bool shouldRelayout(_StageFlow oldDelegate) =>
      _picture != oldDelegate._picture ||
      _button != oldDelegate._button ||
      slots.length != oldDelegate.slots.length;
}

/// Mirrors [path] in a box this wide for a page read from the right.
Path _facing(Path path, double width, bool mirrored) => mirrored
    ? path.transform(
        (Matrix4.translationValues(
          width,
          0,
          0,
        )..scaleByDouble(-1, 1, 1, 1)).storage,
      )
    : path;

Path _outlineOf(_Stage stage, _Slot slot, double box, bool mirrored) {
  final form = stage.form;
  final path = stageOutline(
    Rect.fromLTWH(0, 0, math.max(0, slot.width.value), form.height),
    StageForm.corner,
    Offset(stage.playX - slot.start.value, form.playTop),
    stage.notchRadius * slot.front.value.clamp(0.0, 1.0),
  );
  return _facing(path, box, mirrored);
}

class _PictureClipper extends CustomClipper<Path> {
  _PictureClipper({
    required this.stage,
    required this.slot,
    required this.mirrored,
  }) : super(reclip: stage);

  final _Stage stage;
  final _Slot slot;
  final bool mirrored;

  @override
  Path getClip(Size size) => _outlineOf(stage, slot, size.width, mirrored);

  @override
  bool shouldReclip(_PictureClipper oldClipper) => true;
}

/// The mark of the keyboard on the picture in front.
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.stage,
    required this.slot,
    required this.color,
    required this.mirrored,
  }) : super(repaint: stage);

  final _Stage stage;
  final _Slot slot;
  final Color color;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    _outlineOf(stage, slot, size.width, mirrored),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..color = color,
  );

  @override
  bool shouldRepaint(_RingPainter oldDelegate) => true;
}

class _Picture extends StatelessWidget {
  const _Picture({
    required this.slot,
    required this.stage,
    required this.kick,
    required this.ringed,
    required this.seen,
    required this.songs,
    required this.onSong,
    required this.onPoint,
    required this.onTap,
    required this.onHover,
    required this.onPress,
  });

  final _Slot slot;
  final _Stage stage;
  final CoverKick? kick;
  final bool ringed;
  final bool seen;
  final StageSongs? songs;
  final ValueChanged<StageSong> onSong;
  final ValueChanged<int?> onPoint;
  final VoidCallback onTap;
  final ValueChanged<bool>? onHover;
  final ValueChanged<bool> onPress;

  @override
  Widget build(BuildContext context) {
    final pick = slot.pick;
    final menu = seen ? pick.onMenu : null;
    final mirrored = Directionality.of(context) == TextDirection.rtl;
    final now = pick.now;
    final details = now?.song == null
        ? pick.details
        : [now!.song!, ?now.artist].join(', ');
    Widget picture = PlayerArtworkTheme(
      // A face of its own brings its own colours.
      artUri: pick.face == null ? pick.tint : null,
      animates: false,
      child: _PictureFace(
        slot: slot,
        stage: stage,
        kick: kick,
        ringed: ringed,
        details: details,
        songs: songs,
        onSong: onSong,
        onPoint: onPoint,
      ),
    );
    if (onHover case final onHover?) {
      picture = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => onHover(true),
        onExit: (_) => onHover(false),
        child: picture,
      );
    }
    return ExcludeSemantics(
      excluding: !seen,
      child: Semantics(
        container: true,
        button: true,
        label: pick.title,
        value: details,
        onTap: pick.onOpen,
        onLongPress: menu == null ? null : () => menu(context, null),
        // The songs beside it are buttons of their own.
        excludeSemantics: songs == null,
        explicitChildNodes: songs != null,
        child: ClipPath(
          clipper: _PictureClipper(
            stage: stage,
            slot: slot,
            mirrored: mirrored,
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: seen ? onTap : null,
            onTapDown: seen ? (_) => onPress(true) : null,
            onTapUp: (_) => onPress(false),
            onTapCancel: () => onPress(false),
            onLongPress: menu == null || isDesktopPlatform
                ? null
                : () => menu(context, null),
            onSecondaryTapUp: menu == null
                ? null
                : (details) => menu(context, details.globalPosition),
            child: picture,
          ),
        ),
      ),
    );
  }
}

/// What the shapes of a picture stand on: a little quieter than a cover's
/// container. The two containers of a black and white cover are light and
/// dark, and their middle leaves no text legible.
@visibleForTesting
Color stageField(ColorScheme scheme) {
  final quiet = scheme.secondaryContainer;
  final full = scheme.primaryContainer;
  return ThemeData.estimateBrightnessForColor(quiet) ==
          ThemeData.estimateBrightnessForColor(full)
      ? Color.lerp(quiet, full, 0.5)!
      : quiet;
}

class _PictureFace extends StatelessWidget {
  const _PictureFace({
    required this.slot,
    required this.stage,
    required this.kick,
    required this.ringed,
    required this.details,
    required this.songs,
    required this.onSong,
    required this.onPoint,
  });

  final _Slot slot;
  final _Stage stage;
  final CoverKick? kick;
  final bool ringed;
  final String details;
  final StageSongs? songs;
  final ValueChanged<StageSong> onSong;
  final ValueChanged<int?> onPoint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final face =
        slot.pick.face?.call(context, StageView._(slot, stage)) ??
        _face(context, scheme);
    if (!ringed) return face;
    return CustomPaint(
      foregroundPainter: _RingPainter(
        stage: stage,
        slot: slot,
        color: scheme.primary,
        mirrored: Directionality.of(context) == TextDirection.rtl,
      ),
      child: face,
    );
  }

  Widget _face(BuildContext context, ColorScheme scheme) {
    final pick = slot.pick;
    final form = stage.form;
    final whole = pick.whole;
    final field = whole ? scheme.primaryContainer : stageField(scheme);
    final sides = _sides(
      form,
      stage.frontWidth,
      whole ? 0 : pick.covers.length,
    );
    return ColoredBox(
      color: field,
      child: Flow(
        clipBehavior: Clip.none,
        delegate: _PictureFlow(
          slot: slot,
          stage: stage,
          sides: sides,
          mirrored: Directionality.of(context) == TextDirection.rtl,
          kick: kick,
        ),
        children: [
          for (final (index, side) in sides.indexed)
            ExcludeSemantics(
              child: whole
                  ? pick.covers.first(context, side)
                  : ClipPath(
                      clipper: _PieceClipper(
                        index: index,
                        turn: slot.turn,
                        turns: slot.turn.moving,
                        heart: pick.heart,
                        kick: kick,
                      ),
                      child: pick.covers[index](context, side),
                    ),
            ),
          SizedBox(key: slot.lift),
          if (form.over) _Shade(field: field),
          TickerMode(
            enabled: slot.front.target >= 0.5,
            child: _Words(
              pick: pick,
              details: details,
              whole: whole,
              form: form,
              songs: songs,
              onSong: onSong,
              onPoint: onPoint,
            ),
          ),
        ],
      ),
    );
  }
}

/// How wide the whole picture is taken for its pieces or its one cover.
double _reach(StageForm form, double width, bool whole) {
  final height = form.height;
  if (!form.over) return height;
  final reach = math.max(width, height);
  return whole ? reach : math.min(reach, height * 1.2);
}

/// The sides the covers of a picture are laid out at, the largest they get:
/// those of its [pieces], or its one whole cover with none.
List<double> _sides(StageForm form, double frontWidth, int pieces) {
  final reach = _reach(form, frontWidth, pieces == 0);
  if (pieces == 0) return [reach];
  // A phone has no room for the last piece beside its words.
  final count = math.min(pieces, form.over ? 3 : stagePieces.length);
  return [
    for (var i = 0; i < count; i++)
      stagePieces[i].radius * reach * 2 * (i == 0 ? 1.18 : 1.05),
  ];
}

class _PictureFlow extends FlowDelegate {
  _PictureFlow({
    required this.slot,
    required this.stage,
    required this.sides,
    required this.mirrored,
    required this.kick,
  }) : _size = Size(stage.frontWidth, stage.form.height),
       _over = stage.form.over,
       super(repaint: Listenable.merge([stage, kick]));

  final _Slot slot;
  final _Stage stage;
  final List<double> sides;
  final bool mirrored;
  final CoverKick? kick;
  final Size _size;
  final bool _over;

  bool get _whole => slot.pick.whole;

  int get _lift => sides.length;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) {
    if (i < sides.length) return BoxConstraints.tight(Size.square(sides[i]));
    if (i == _lift) return BoxConstraints.tight(Size.square(_size.height));
    if (!_over) {
      return BoxConstraints.tight(
        Size(
          math.max(0, _size.width - _size.height - 30 + StageSongList.reach),
          _size.height,
        ),
      );
    }
    return BoxConstraints.tight(_size);
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    final form = stage.form;
    final box = context.size.width;
    final height = form.height;
    final width = slot.width.value;
    final front = slot.front.value.clamp(0.0, 1.0);
    final hover = slot.hover.value * (1 - front);

    void put(int i, double x, double y, double side, {double opacity = 1}) {
      final laid = context.getChildSize(i)!;
      final scale = side / laid.width;
      context.paintChild(
        i,
        opacity: opacity,
        transform: Matrix4.identity()
          ..translateByDouble(mirrored ? box - x - side : x, y, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1),
      );
    }

    final reach = _reach(form, width, _whole);
    if (_whole) {
      final side = reach * (1 + 0.035 * hover);
      final middle = width < reach ? width / 2 : reach / 2;
      put(0, middle - side / 2, (height - side) / 2, side);
      put(_lift, middle - height / 2, 0, height);
    } else {
      final open = smooth(
        segment(width, 60, form.over ? height * 1.17 : height),
      );
      // Beside the words the pieces keep to the square before them.
      final across = form.over ? math.max(width, reach) : reach;
      final main = stagePieces.first;
      final lead = mix(width / 2 - main.x * across, 0, open);
      final shown = smooth(segment(width, reach * 0.72, reach * 1.02));
      final drop = form.over ? 0.0 : 0.078;
      for (var i = sides.length - 1; i >= 0; i--) {
        final piece = stagePieces[i];
        final grown = i > 0
            ? shown
            : form.over
            ? mix(1.12, 1, open)
            : 1.12;
        final radius =
            piece.radius *
            reach *
            grown *
            (1 +
                0.05 * hover +
                0.12 * slot.called[i].value +
                0.12 * (kick?.of(i).abs() ?? 0));
        if (radius < 1) continue;
        final x = lead + piece.x * across;
        final y =
            (height - reach) / 2 + (piece.y + (i == 0 ? 0 : drop)) * reach;
        put(i, x - radius, y - radius, radius * 2);
      }
      final radius = main.radius * reach;
      put(
        _lift,
        lead + main.x * across - radius,
        (height - reach) / 2 + main.y * reach - radius,
        radius * 2,
      );
    }
    final said = smooth(segment(front, 0.55, 1));
    if (said < 0.01) return;
    if (form.over) {
      put(_lift + 1, 0, 0, box, opacity: said);
      put(_lift + 2, 0, 0, box, opacity: said);
    } else {
      final words = context.getChildSize(_lift + 1)!.width;
      if (words > 0) {
        put(
          _lift + 1,
          height + 30 - StageSongList.reach,
          0,
          words,
          opacity: said,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PictureFlow oldDelegate) => true;

  @override
  bool shouldRelayout(_PictureFlow oldDelegate) =>
      _size != oldDelegate._size ||
      _over != oldDelegate._over ||
      !listEquals(sides, oldDelegate.sides);
}

class _PieceClipper extends CustomClipper<Path> {
  _PieceClipper({
    required this.index,
    required this.turn,
    required this.turns,
    required this.heart,
    required this.kick,
  }) : super(
         reclip: Listenable.merge([
           kick,
           if (turns && !heart) PlayingPhase.turn,
         ]),
       );

  final int index;
  final _HeldTurn turn;
  final bool turns;
  final bool heart;
  final CoverKick? kick;

  @override
  Path getClip(Size size) {
    final kicked = kick?.of(index) ?? 0;
    final double angle;
    if (heart) {
      angle = kicked + (index == 0 ? 0 : (index.isOdd ? 0.22 : -0.2));
    } else {
      angle = turn.angle * (index.isOdd ? -1 : 1) + kicked * 1.6;
    }
    final shape = heart ? SoftShape.heart : stagePieces[index].shape;
    final middle = size.width / 2;
    return placePath(shape.path, middle, middle, middle, angle);
  }

  @override
  bool shouldReclip(_PieceClipper oldClipper) =>
      index != oldClipper.index ||
      turn != oldClipper.turn ||
      turns != oldClipper.turns ||
      heart != oldClipper.heart ||
      kick != oldClipper.kick;
}

/// Quiets the picture under its words.
class _Shade extends StatelessWidget {
  const _Shade({required this.field});

  final Color field;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ground = scheme.brightness == Brightness.dark
        ? scheme.surface
        : Color.lerp(field, Colors.white, 0.5)!;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            ground.withValues(alpha: 0),
            ground.withValues(alpha: 0.84),
            ground.withValues(alpha: 0.95),
          ],
          stops: const [0.4, 0.78, 1],
        ),
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({
    required this.pick,
    required this.details,
    required this.whole,
    required this.form,
    required this.songs,
    required this.onSong,
    required this.onPoint,
  });

  final StagePick pick;
  final String details;
  final bool whole;
  final StageForm form;
  final StageSongs? songs;
  final ValueChanged<StageSong> onSong;
  final ValueChanged<int?> onPoint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = form.over
        ? scheme.onSurface
        : whole
        ? scheme.onPrimaryContainer
        : scheme.onSecondaryContainer;
    final note = form.over
        ? scheme.onSurfaceVariant
        : ink.withValues(alpha: 0.82);
    final now = pick.now;
    final wave = now == null
        ? null
        : ProgressWave(
            duration: now.duration,
            playing: now.playing,
            at: now.at,
            color: scheme.primary,
          );
    final title = theme.textTheme.headlineSmall!.copyWith(
      color: ink,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
      height: 1.18,
    );
    if (form.over) {
      return IgnorePointer(child: _over(context, title, note, wave));
    }
    final large = title.copyWith(fontSize: 29);
    if (songs case final songs?) {
      return _withSongs(context, large, note, wave, songs, scheme.primary);
    }
    return IgnorePointer(child: _beside(context, large, note, wave));
  }

  /// How far before the picture's edge words end, and what stands beside Play.
  static const _end = 22.0;
  double get _beforePlay => form.playInset + form.playRadius + 8 + 16;

  static const _underSongs = 10.0;

  /// Where a row of songs ends whose bottom is [over] the list's: it follows
  /// the notch around Play.
  double _songEnd(double over) {
    final radius = form.playRadius + 8;
    final above = form.playTop - (form.height - _underSongs - over);
    if (above >= radius) return 12;
    final low = math.max(0.0, above);
    return form.playInset + math.sqrt(radius * radius - low * low) + 8;
  }

  TextStyle _detail(BuildContext context, Color note) =>
      Theme.of(context).textTheme.bodyLarge!.copyWith(
        fontSize: 15,
        height: 1.4,
        fontWeight: FontWeight.w500,
        color: note,
      );

  /// The title, one line about it, which the wave takes while it plays, and
  /// its songs.
  Widget _withSongs(
    BuildContext context,
    TextStyle title,
    Color note,
    Widget? wave,
    StageSongs songs,
    Color accent,
  ) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: _underSongs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IgnorePointer(
          child: Padding(
            padding: const EdgeInsetsDirectional.only(
              start: StageSongList.reach,
              end: _end,
            ),
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    pick.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: title,
                  ),
                  const SizedBox(height: 4),
                  wave ??
                      Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _detail(context, note),
                      ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: StageSongList(
            songs: songs,
            onPlay: onSong,
            onPoint: onPoint,
            ink: title.color!,
            accent: accent,
            endOf: _songEnd,
          ),
        ),
      ],
    ),
  );

  Widget _over(
    BuildContext context,
    TextStyle title,
    Color note,
    Widget? wave,
  ) {
    final motion = AppMotion.surface(context);
    final play = form.playRadius * 2 + 16;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 20, end: play),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FittingTitle(pick.title, style: title, largest: 25, smallest: 19.5),
          const SizedBox(height: 2),
          RollingLine(
            details,
            style: Theme.of(context).textTheme.bodyMedium!.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: note,
            ),
          ),
          AnimatedSize(
            duration: motion.duration,
            curve: motion.curve,
            alignment: Alignment.topCenter,
            child: wave == null
                ? const SizedBox(width: double.infinity, height: 17)
                : Padding(
                    padding: const EdgeInsetsDirectional.only(
                      top: 4,
                      bottom: 8,
                      end: 10,
                    ),
                    child: wave,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _beside(
    BuildContext context,
    TextStyle title,
    Color note,
    Widget? wave,
  ) {
    final style = _detail(context, note);
    final now = pick.now;
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: StageSongList.reach,
        end: _end,
        top: 26,
        bottom: 28,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            pick.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: title,
          ),
          const SizedBox(height: 6),
          if (now?.song case final song?) ...[
            RollingLine(
              song,
              style: style.copyWith(fontWeight: FontWeight.w600),
            ),
            if (now?.artist case final artist? when artist.isNotEmpty)
              RollingLine(artist, style: style),
          ] else
            Text(
              pick.details,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          const Spacer(),
          if (wave != null)
            Padding(
              padding: EdgeInsetsDirectional.only(end: _beforePlay - _end),
              child: wave,
            ),
        ],
      ),
    );
  }
}

/// A title on one line, set smaller before it takes a second one.
class _FittingTitle extends StatelessWidget {
  const _FittingTitle(
    this.text, {
    required this.style,
    required this.largest,
    required this.smallest,
  });

  final String text;
  final TextStyle style;
  final double largest;
  final double smallest;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: style.copyWith(fontSize: largest),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final size = largest * math.min(1, constraints.maxWidth / painter.width);
      painter.dispose();
      return Text(
        text,
        maxLines: size < smallest ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: style.copyWith(fontSize: math.max(smallest, size)),
      );
    },
  );
}

/// The stage's one Play, in the corner the picture in front leaves for it.
class _StagePlay extends StatelessWidget {
  const _StagePlay({
    required this.stage,
    required this.front,
    required this.label,
    required this.of,
    required this.playing,
    required this.loading,
    required this.turns,
    required this.action,
    required this.onPressed,
  });

  final _Stage stage;
  final _Slot front;
  final String label;

  /// What it plays, for a screen reader.
  final String of;
  final bool playing;
  final bool loading;
  final bool turns;
  final StageAction? action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final action = this.action;
    if (action == null) {
      return _button(context, scheme.primary, scheme.onPrimary, null);
    }
    final still = MediaQuery.disableAnimationsOf(context);
    // The button takes the colours of the picture that comes to the front.
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: action.color),
      duration: still
          ? Duration.zero
          : MotionPace.duration(const Duration(milliseconds: 280)),
      builder: (context, color, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: action.progress ?? 0),
        duration: still || action.progress == null
            ? Duration.zero
            : MotionPace.duration(const Duration(milliseconds: 420)),
        builder: (context, level, _) =>
            _button(context, color!, action.onColor, level),
      ),
    );
  }

  Widget _button(BuildContext context, Color fill, Color ink, double? level) {
    final side = stage.form.playRadius * 2;
    final icon =
        action?.icon ??
        (playing ? Icons.pause_rounded : Icons.play_arrow_rounded);
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        enabled: onPressed != null,
        label: '$label, $of',
        onTap: onPressed,
        excludeSemantics: true,
        child: ExpressivePressable.tracking(
          enabled: onPressed != null,
          pressedScale: 0.92,
          child: CustomPaint(
            painter: _PlayPainter(
              stage: stage,
              color: fill,
              turns: turns,
              level: level ?? 0,
              levelColor: ink.withValues(alpha: 0.28),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                // A finger still down must not play a different pick.
                key: ObjectKey(front),
                onTap: onPressed,
                customBorder: const CircleBorder(),
                splashFactory: NoSplash.splashFactory,
                overlayColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.focused)
                      ? ink.withValues(alpha: 0.14)
                      : states.contains(WidgetState.hovered)
                      ? ink.withValues(alpha: 0.06)
                      : Colors.transparent,
                ),
                child: Center(
                  child: loading
                      ? AppLoadingIndicator(size: side * 0.36, color: ink)
                      : GlyphSwap(
                          value: icon,
                          child: AppIcon(icon, size: side * 0.43, color: ink),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayPainter extends CustomPainter {
  _PlayPainter({
    required this.stage,
    required this.color,
    required this.turns,
    required this.level,
    required this.levelColor,
  }) : super(repaint: Listenable.merge([stage, if (turns) PlayingPhase.turn]));

  final _Stage stage;
  final Color color;
  final bool turns;

  /// How full the button is, from its bottom.
  final double level;
  final Color levelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    final heart = stage.shape.shape == SoftShape.heart;
    final path = placePath(
      stage.shape.path,
      middle,
      middle,
      middle,
      heart ? 0 : stage.playTurn.angle,
    );
    canvas.drawPath(path, Paint()..color = color);
    if (level <= 0) return;
    canvas
      ..save()
      ..clipPath(path)
      ..drawRect(
        Rect.fromLTRB(0, size.height * (1 - level), size.width, size.height),
        Paint()..color = levelColor,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_PlayPainter oldDelegate) =>
      color != oldDelegate.color ||
      turns != oldDelegate.turns ||
      level != oldDelegate.level ||
      levelColor != oldDelegate.levelColor;
}
