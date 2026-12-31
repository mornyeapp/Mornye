import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_look/look_arrival.dart';
import 'package:mornye/widgets/player_look/look_art_painters.dart';
import 'package:mornye/widgets/player_look/look_near_hit.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_seek_drag.dart';
import 'package:mornye/widgets/player_look/look_words.dart';

/// The turn every disc and reel shares, so a player that opens goes on where
/// the small one was.
abstract final class LookSpin {
  static final _phase = DecorativePhase(const Duration(milliseconds: 5200));
  static final _byHand = ValueNotifier<double>(0);
  static final turn = _SpinAngle();
  static int _views = 0;

  static void _retain() {
    if (_views++ == 0) _phase.start();
  }

  static void _release() {
    if (--_views == 0) _phase.stop();
  }

  /// A finger turns the disc by [angle].
  static void turnBy(double angle) => _byHand.value += angle;
}

class _SpinAngle extends ChangeNotifier implements ValueListenable<double> {
  late final _source = Listenable.merge([LookSpin._phase, LookSpin._byHand]);

  @override
  double get value =>
      LookSpin._phase.value * math.pi * 2 + LookSpin._byHand.value;

  @override
  void addListener(VoidCallback listener) => _source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _source.removeListener(listener);
}

/// A song's cover with what its disc or cassette needs to know.
@immutable
class _Face {
  const _Face({
    required this.song,
    required this.uri,
    required this.dye,
    required this.title,
    required this.artist,
    required this.length,
  });

  final String song;
  final String? uri;
  final LookDye dye;
  final String title;
  final String artist;
  final String length;
}

/// The song's cover, or the picture people put in its place, [side] wide.
class LookCoverView extends StatelessWidget {
  const LookCoverView({super.key, required this.look, required this.side});

  final PlayerLook look;
  final double side;

  @override
  Widget build(BuildContext context) {
    if (look.picture case final id?) return LookOwnCover(id: id);
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 280), Curves.easeOut),
    );
    final width = side * MediaQuery.devicePixelRatioOf(context);
    return PlayerArtwork(
      artUri: LookPlayback.of(context).artUri,
      colorScheme: Theme.of(context).colorScheme,
      cacheWidth: width > PlayerArtwork.miniCacheWidth
          ? PlayerArtwork.transitionCacheWidth(context)
          : PlayerArtwork.miniCacheWidth,
      iconSize: side * .28,
      crossfade: fade,
    );
  }
}

/// What stands for the song's cover: the cover itself, a record, a
/// turntable, a CD, a cassette or the words being sung.
class LookArtView extends ConsumerStatefulWidget {
  const LookArtView({
    super.key,
    required this.look,
    required this.art,
    required this.cover,
    this.radius = 20,
    this.touches = true,
  });

  final PlayerLook look;

  /// [PlayerLook.art], or the cover for a song without timed words.
  final LookArt art;

  /// The scheme of the song's cover, whatever colors the player has.
  final ColorScheme cover;
  final double radius;

  /// Whether a finger can turn the disc and move the arm.
  final bool touches;

  @override
  ConsumerState<LookArtView> createState() => _LookArtViewState();
}

class _LookArtViewState extends ConsumerState<LookArtView>
    with TickerProviderStateMixin {
  AnimationController? _flip;
  AnimationController get _change => _flip ??=
      AnimationController(
        vsync: SteadyStartTicks(this, smoothGaps: true),
        value: 1,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _old != null && mounted) {
          setState(() => _old = null);
        }
      });

  /// 1 while the arm is on the record and the record out of its sleeve.
  AnimationController? _lift;
  AnimationController get _on => _lift ??= AnimationController(vsync: this);
  double? _target;
  _Face? _now;
  _Face? _old;
  int _index = 0;

  /// 1 for a song further on, -1 for one further back.
  int _way = 1;
  bool _spinning = false;
  var _turn = LookPhase(LookSpin.turn);
  LookSeek? _seek;
  double _grip = 0;
  double _seekFrom = 0;
  bool _onArm = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(LookArtView old) {
    super.didUpdateWidget(old);
    _follow();
  }

  bool get _still => MaterialMotionScope.reduced(context);

  /// Whether it first shows in place of a player that is there already: on
  /// the card that player goes over into, or on the player a card becomes.
  bool get _takesOver {
    final arrival = context.getInheritedWidgetOfExactType<LookArrival>();
    if (arrival != null) return arrival.entrance.value < 1;
    final above = ModalRoute.of(context)?.secondaryAnimation;
    return above != null && !above.isDismissed;
  }

  AppMotionSpec get _slide => AppMotionSpec(
    AppMotion.spatialSlow(
      context,
      const AppMotionSpec(Duration(milliseconds: 650), Curves.easeInOut),
    ).duration,
    Curves.easeInOut,
  );

  void _follow() {
    final playback = LookPlayback.of(context);
    final picture = widget.look.picture;
    final own = picture == null ? null : LookPictures.instance.peek(picture);
    final song = playback.item?.id ?? '';
    final face = _Face(
      song: song,
      uri: playback.artUri,
      dye: LookDye.of(own?.color ?? widget.cover.primary),
      title: playback.title,
      artist: playback.artist,
      length: formatClock(playback.duration.inSeconds),
    );
    final live = LookStill.moves(context);
    final moves = live && !_still;
    final flips = widget.art == LookArt.record || widget.art == LookArt.tape;
    if (_old != null && (!moves || !flips)) {
      _change.stop();
      _old = null;
    }
    if (_now != null && song != _now!.song) {
      _way = playback.index >= _index ? 1 : -1;
      // The cassette changes face edge-on, and a record under its sleeve.
      // Until then just replace the unseen side. After the middle, fold
      // back from the current angle instead of opening all the way first.
      if (moves &&
          flips &&
          (_old == null || _old!.song == song || _change.value > .5)) {
        final start = _old == null ? 0.0 : 1 - _change.value;
        _old = _now;
        _change
          ..duration = _slide.duration
          ..forward(from: start);
      }
    }
    _index = playback.index;
    final on = playback.playing ? 1.0 : 0.0;
    final lifts = widget.art == LookArt.record || widget.art == LookArt.deck;
    if (_now == null && lifts && moves && _takesOver) _on.value = _target = on;
    _now = face;
    if (!moves || !lifts) {
      _target = null;
      if (lifts && _still && (_on.isAnimating || _on.value != on)) {
        _on.value = on;
      } else {
        _lift?.stop();
      }
    } else if (!_onArm && _target != on) {
      _target = on;
      // One beside the middle starts to play when it gets there.
      final motion = AppMotion.spatialSlow(
        context,
        const AppMotionSpec(Duration(milliseconds: 600), Curves.easeInOut),
      );
      _on.animateTo(on, duration: motion.duration * 1.4, curve: motion.curve);
    }
    final turns =
        widget.art.round ||
        widget.art == LookArt.record ||
        widget.art == LookArt.deck ||
        widget.art == LookArt.tape;
    _spin(
      turns &&
          playback.playing &&
          moves &&
          MaterialMotionScope.allows(
            context,
            MaterialMotionTier.mid,
            MotionArea.player,
          ) &&
          !ref.read(calmAnimationsProvider(MotionArea.player)),
    );
    // A paused record can still be turned by hand.
    _turn = _turn.moving(live && (_spinning || widget.touches));
  }

  void _spin(bool on) {
    if (on == _spinning) return;
    _spinning = on;
    on ? LookSpin._retain() : LookSpin._release();
  }

  @override
  void dispose() {
    _spin(false);
    _flip?.dispose();
    _lift?.dispose();
    super.dispose();
  }

  // The cover, or the picture people put in its place.
  Widget _picture(_Face face, double side, {AppMotionSpec? fade}) {
    final id = widget.look.picture;
    if (id != null) return LookOwnCover(id: id);
    final width = side * MediaQuery.devicePixelRatioOf(context);
    return PlayerArtwork(
      artUri: face.uri,
      crossfade: fade,
      colorScheme: Theme.of(context).colorScheme,
      // One decode serves every size a player is shown in.
      cacheWidth: width > PlayerArtwork.miniCacheWidth
          ? PlayerArtwork.transitionCacheWidth(context)
          : PlayerArtwork.miniCacheWidth,
      iconSize: side * .28,
    );
  }

  Widget _turning(Widget child) => AnimatedBuilder(
    animation: _turn,
    builder: (context, child) =>
        Transform.rotate(angle: _turn.value, child: child),
    child: RepaintBoundary(child: child),
  );

  Widget _vinyl(_Face face, double side, double label) {
    final finish = widget.look.finish(LookArt.disc);
    final page = Theme.of(context).colorScheme.surface;
    final printed = finish == LookFinish.picture;
    final inner = printed ? side * .994 : side * label;
    CustomPaint paint({required bool over}) => CustomPaint(
      size: Size.square(side),
      painter: LookVinylPainter(
        finish: finish,
        dye: face.dye,
        page: page,
        label: label,
        over: over,
      ),
    );
    return SizedBox.square(
      dimension: side,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          RepaintBoundary(child: paint(over: false)),
          SizedBox.square(
            dimension: inner,
            child: ClipOval(child: _turning(_picture(face, inner))),
          ),
          RepaintBoundary(child: paint(over: true)),
        ],
      ),
    );
  }

  Widget _cd(_Face face, double side) {
    final silver = widget.look.finish(LookArt.cd) == LookFinish.silver;
    final dark = Theme.of(context).brightness == Brightness.dark;
    CustomPaint paint({required bool over}) => CustomPaint(
      size: Size.square(side),
      painter: LookCdPainter(silver: silver, dark: dark, over: over),
    );
    return SizedBox.square(
      dimension: side,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          RepaintBoundary(child: paint(over: false)),
          if (!silver)
            ClipPath(
              clipper: const LookCdClipper(),
              child: _turning(
                SizedBox.square(dimension: side, child: _picture(face, side)),
              ),
            ),
          RepaintBoundary(child: paint(over: true)),
        ],
      ),
    );
  }

  Widget _tape(_Face face, double side) {
    final playback = LookPlayback.of(context);
    final u = side / 100;
    final finish = widget.look.finish(LookArt.tape);
    CustomPaint paint(LookTapeLayer layer) => CustomPaint(
      size: Size(side, side * LookArt.tape.tall),
      painter: LookTapePainter(
        finish: finish,
        dye: face.dye,
        place: playback.place,
        turn: _turn,
        title: face.title,
        artist: face.artist,
        length: face.length,
        fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
        layer: layer,
      ),
    );
    const strip = LookTapePainter.strip;
    return SizedBox(
      width: side,
      height: side * LookArt.tape.tall,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (finish == LookFinish.tapeClear)
            RepaintBoundary(child: paint(LookTapeLayer.backing)),
          RepaintBoundary(child: paint(LookTapeLayer.shell)),
          Positioned(
            left: strip.left * u,
            top: strip.top * u,
            width: strip.width * u,
            height: strip.height * u,
            child: ClipRRect(
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(1.6 * u),
              ),
              child: _picture(face, strip.width * u),
            ),
          ),
          RepaintBoundary(child: paint(LookTapeLayer.window)),
        ],
      ),
    );
  }

  Widget _cover(double side) {
    final finish = widget.look.finish(LookArt.cover);
    final cover = LookCoverView(look: widget.look, side: side);
    if (finish == LookFinish.print) {
      return CustomPaint(
        painter: LookPaperPainter(),
        child: Padding(padding: EdgeInsets.all(side * .052), child: cover),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(
        finish == LookFinish.sharp ? math.min(3, widget.radius) : widget.radius,
      ),
      child: SizedBox.square(dimension: side, child: cover),
    );
  }

  /// How far the change to the new song is, from 0 to 1.
  double get _moved => Curves.easeInOut.transform(_change.value.clamp(0, 1));

  Widget _record(double side) {
    final sleeve = side * .8;
    final disc = sleeve * .955;
    final radius = math.min(widget.radius, side * .02);
    final before = _old;
    final after = _now!;
    late final first = _vinyl(before!, disc, .345);
    late final last = _vinyl(after, disc, .345);
    final cover = _picture(
      after,
      sleeve,
      fade: LookStill.moves(context) ? _slide : null,
    );
    return AnimatedBuilder(
      animation: Listenable.merge([_on, _change]),
      builder: (context, _) {
        final t = before == null ? 1.0 : _moved;
        final away = 1 - (2 * t - 1).abs();
        final out =
            (.14 + .86 * _on.value) *
            (1 - Curves.easeInOut.transform((away * 1.5).clamp(0, 1)));
        final middle = sleeve / 2 + (side - disc / 2 - sleeve / 2) * out;
        return SizedBox(
          width: side,
          height: sleeve,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: middle - disc / 2,
                top: (sleeve - disc) / 2,
                child: t > .5 ? last : first,
              ),
              // The sleeve darkens the record right beside it, not the page.
              Positioned(
                left: middle - disc / 2,
                top: (sleeve - disc) / 2,
                width: disc,
                height: disc,
                child: ClipOval(
                  child: Stack(
                    children: [
                      Positioned(
                        left: sleeve - middle + disc / 2,
                        top: 0,
                        bottom: 0,
                        width: side * .05,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Color(0x99000000),
                                Color(0x44000000),
                                Color(0x00000000),
                              ],
                              stops: [0, .35, 1],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0x42000000),
                        blurRadius: side * .035,
                        offset: Offset(0, side * .01),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: SizedBox.square(
                      dimension: sleeve,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          cover,
                          const CustomPaint(painter: LookSleevePainter()),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Both songs while one gives way to the other, [reach] apart.
  Widget _passing(double reach, Widget child) {
    return StepSwap.passing(
      value: _now!.song,
      step: _way,
      distance: reach,
      motion: _slide,
      fade: 1.25,
      moving: LookStill.moves(context),
      child: child,
    );
  }

  Widget _deck(double side) {
    final playback = LookPlayback.of(context);
    final disc = side * LookArm.radius * 2;
    return SizedBox.square(
      dimension: side,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            bottom: 0,
            width: disc,
            height: disc,
            child: _passing(side * 1.2, _vinyl(_now!, disc, .36)),
          ),
          Positioned.fill(
            // It moves with the song, not with every step of the disc.
            child: RepaintBoundary(
              child: CustomPaint(
                painter: LookArmPainter(
                  place: playback.place,
                  on: _on,
                  accent: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _flipping(double side) {
    final before = _old;
    final after = _now!;
    late final first = _tape(before!, side);
    late final last = _tape(after, side);
    return AnimatedBuilder(
      animation: _change,
      builder: (context, _) {
        final t = before == null ? 1.0 : _moved;
        final open = math.cos(math.pi * t).abs().clamp(.02, 1.0);
        return Transform.scale(scaleX: open, child: t > .5 ? last : first);
      },
    );
  }

  // ---- a finger on the disc or the arm

  Offset _middle(Size size) => widget.art == LookArt.deck
      ? LookArm.middle * size.width
      : size.center(Offset.zero);

  bool _nearArm(Offset at, Size size) {
    final place = LookPlayback.of(context).place.value;
    final needle = LookArm.needle(place, _on.value) * size.width;
    return (at - needle).distance < math.max(44, size.width * .13);
  }

  void _start(DragStartDetails details, Size size) {
    final playback = LookPlayback.of(context);
    final at = details.localPosition;
    _seek = playback.beginSeek();
    _onArm = _seek != null && widget.art == LookArt.deck && _nearArm(at, size);
    _grip = (at - _middle(size)).direction;
    _seekFrom = playback.at.value.inMilliseconds / 1000;
    if (_onArm) {
      _on.animateTo(1, duration: const Duration(milliseconds: 160));
    }
  }

  void _drag(DragUpdateDetails details, Size size) {
    final playback = LookPlayback.of(context);
    final seconds = playback.duration.inMilliseconds / 1000;
    final seek = _seek;
    if (seek == null || seconds <= 0) return;
    if (_onArm) {
      seek.move(LookArm.placeOf(details.localPosition / size.width));
      return;
    }
    final angle = (details.localPosition - _middle(size)).direction;
    final turned = math.atan2(math.sin(angle - _grip), math.cos(angle - _grip));
    _grip = angle;
    LookSpin.turnBy(turned);
    // One turn is 18 seconds of the song.
    _seekFrom = (_seekFrom + turned / (math.pi * 2) * 18).clamp(0, seconds);
    seek.move(_seekFrom / seconds);
  }

  void _end(bool keep) {
    final seek = _seek;
    if (seek == null) return;
    _seek = null;
    unawaited(seek.finish(keep: keep));
    if (_onArm && mounted) {
      _target = LookPlayback.of(context).playing ? 1 : 0;
      if (_target == 0) {
        _on.animateTo(0, duration: const Duration(milliseconds: 500));
      }
    }
    _onArm = false;
  }

  Widget _held(Size size, Widget child) {
    final turns = widget.art.round || widget.art == LookArt.deck;
    if (!widget.touches || !turns) return child;
    final playback = LookPlayback.of(context);
    final turned = RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      gestures: {
        TapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              TapGestureRecognizer.new,
              (tap) => tap.onTap = playback.toggle,
            ),
        LookSeekDrag: GestureRecognizerFactoryWithHandlers<LookSeekDrag>(
          LookSeekDrag.new,
          (pan) => pan
            // Ahead of the page's own drags, which close the player.
            ..gestureSettings = const DeviceGestureSettings(touchSlop: 7)
            ..onStart = ((details) => _start(details, size))
            ..onUpdate = ((details) => _drag(details, size))
            ..finish = _end,
        ),
      },
      child: child,
    );
    if (widget.art != LookArt.deck) return turned;
    // Around a turntable's record there may be a timeline under its arm.
    return LookNearHit(
      near: (at) =>
          (at - _middle(size)).distance < LookArm.radius * size.width ||
          _nearArm(at, size),
      child: turned,
    );
  }

  Widget _drawn(LookArt art, Size size) {
    final side = size.width;
    return switch (art) {
      LookArt.cover => _cover(side),
      LookArt.record => _record(side),
      LookArt.deck => _deck(side),
      LookArt.disc => Center(
        child: _passing(side * .7, _vinyl(_now!, side * .98, .36)),
      ),
      LookArt.cd => Center(child: _passing(side * 1.2, _cd(_now!, side * .98))),
      LookArt.tape => _flipping(side),
      LookArt.words => LookWords(
        middle: widget.look.finish(LookArt.words) == LookFinish.wordsMiddle,
        title: widget.look.title,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 420), Curves.easeOutCubic),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return _held(
          size,
          ExcludeSemantics(
            excluding: widget.art != LookArt.words,
            child: AnimatedSwitcher(
              duration: motion.duration,
              switchInCurve: motion.curve,
              switchOutCurve: motion.leaving,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation.drive(
                  Animatable.fromCallback((v) => v.clamp(0.0, 1.0)),
                ),
                child: ScaleTransition(
                  scale: animation.drive(Tween(begin: .84, end: 1)),
                  child: child,
                ),
              ),
              child: SizedBox.fromSize(
                key: ValueKey(widget.art),
                size: size,
                child: _drawn(widget.art, size),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A picture people put in place of every cover, cut square. One that is cut
/// out stands on a ground of its own color.
class LookOwnCover extends StatelessWidget {
  const LookOwnCover({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) => LookPictureBuilder(
    id: id,
    builder: (context, picture) {
      final scheme = Theme.of(context).colorScheme;
      if (picture == null) {
        return ColoredBox(color: scheme.surfaceContainerHighest);
      }
      final image = RawImage(
        image: picture.image,
        fit: picture.cutOut ? BoxFit.contain : BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
      if (!picture.cutOut) return SizedBox.expand(child: image);
      final dye = LookDye.of(picture.color);
      return ColoredBox(
        color: oklch(.86, .05, dye.hue),
        child: FractionallySizedBox(
          widthFactor: .84,
          heightFactor: .84,
          child: image,
        ),
      );
    },
  );
}

/// Reads the picture [id], if there is one, and builds with it once it is
/// there.
class LookPictureBuilder extends StatefulWidget {
  const LookPictureBuilder({
    super.key,
    required this.id,
    required this.builder,
  });

  final String? id;
  final Widget Function(BuildContext context, LookPicture? picture) builder;

  @override
  State<LookPictureBuilder> createState() => _LookPictureBuilderState();
}

class _LookPictureBuilderState extends State<LookPictureBuilder> {
  late Listenable _changes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(LookPictureBuilder old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _load();
  }

  void _load() {
    _changes = LookPictures.instance.changesFor(widget.id);
    if (widget.id case final id?) LookPictures.instance.load(id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) {
      final id = widget.id;
      return widget.builder(
        context,
        id == null ? null : LookPictures.instance.peek(id, preview: true),
      );
    },
  );
}
