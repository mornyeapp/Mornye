import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/collection_hero/collection_link.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';

/// One cover of a [CoverCollage]: what tells it apart, and how it is drawn.
class CollageCover {
  const CollageCover(this.key, this.builder, {this.onTap});

  final Object key;
  final Widget Function(BuildContext context, double size) builder;

  /// Plays this cover's songs, on a computer.
  final VoidCallback? onTap;
}

/// A playlist's cover made of its songs' covers: one large, the others in
/// soft shapes around it. The cover of the song that plays takes the large
/// place and the others move on by one. As the page scrolls, the pieces fold
/// into the large one.
class CoverCollage extends StatefulWidget {
  const CoverCollage({
    super.key,
    required this.covers,
    required this.size,
    this.lead,
  });

  /// The most covers it shows, and the fewest worth a collage.
  static const most = 5;
  static const fewest = 3;

  /// The side every cover is drawn at in a collage of [size].
  static double coverSide(double size) => size * _places[0].$3 / 412;

  final List<CollageCover> covers;
  final double size;

  /// The key of the cover in the large place; the first one's without it.
  final Object? lead;

  @override
  State<CoverCollage> createState() => _CoverCollageState();
}

/// Left, top and side of each place, on a square 412 wide. The button in the
/// corner fills what they leave.
const _places = [
  (8.0, 12.0, 261.3),
  (277.3, 12.0, 126.7),
  (277.3, 146.7, 126.7),
  (142.7, 281.3, 126.7),
  (8.0, 281.3, 126.7),
];

/// The same with room around it on every side, where they reach its edges.
const _flushPlaces = [
  (0.0, 0.0, 268.0),
  (280.0, 0.0, 132.0),
  (280.0, 140.0, 132.0),
  (140.0, 280.0, 132.0),
  (0.0, 280.0, 132.0),
];

const _shapes = [
  SoftShape.cookie9,
  SoftShape.cookie9,
  SoftShape.clover,
  SoftShape.cookie4,
  SoftShape.cookie6,
];

class _Piece {
  _Piece(
    this.cover,
    this.shape,
    this.place,
    List<(double, double, double)> places, {
    bool enters = false,
  }) : x = _spring(enters ? 78 : places[place].$1),
       y = _spring(enters ? 82 : places[place].$2),
       side = _spring(enters ? 120 : places[place].$3, damping: 0.74),
       melt = StageSpring(place == 0 ? 0 : 1, stiffness: 130),
       presence = StageSpring(enters ? 0 : 1, stiffness: 200, damping: 1) {
    aim(places);
  }

  static StageSpring _spring(double value, {double damping = 0.8}) =>
      StageSpring(value, stiffness: 150, damping: damping);

  /// Null for a place no cover fills.
  CollageCover? cover;
  final SoftShape shape;
  int place;
  bool leaving = false;

  final StageSpring x, y, side, melt, presence;

  // Sliding and lighting a piece do not change its clip.
  late final outline = ValueNotifier(melt.value);

  bool get large => place == 0 && !leaving;

  /// How much it stands out while the pointer is on it, and steps back while
  /// it is on another.
  final lit = StageSpring(0, stiffness: 320, damping: 0.6);
  final dim = StageSpring(0, stiffness: 260, damping: 1);

  void aim(List<(double, double, double)> places) {
    if (leaving) {
      presence.target = 0;
      side.target = 10;
      return;
    }
    x.target = places[place].$1;
    y.target = places[place].$2;
    side.target = places[place].$3;
    melt.target = place == 0 ? 0 : 1;
    presence.target = 1;
  }

  late final springs = [x, y, side, melt, presence, lit, dim];
  bool get resting => springs.every((spring) => spring.isResting);
}

class _Pulse extends ChangeNotifier {
  void beat() => notifyListeners();
}

class _CoverCollageState extends State<CoverCollage>
    with SingleTickerProviderStateMixin {
  final _pulse = _Pulse();
  final _pieces = <_Piece>[];
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _animate = true;

  /// The covers in their places, the large one first.
  List<Object> _order = const [];

  List<(double, double, double)> _spots = _places;
  ValueNotifier<PointedCover?>? _link;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate =
        MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
        TickerMode.valuesOf(context).enabled;
    final link = CollectionLink.maybeOf(context);
    if (link != _link) {
      _link?.removeListener(_point);
      _link = link?..addListener(_point);
    }
    final form = HeroScope.maybeOf(context)?.form ?? CollectionForm.over;
    final spots = form == CollectionForm.over ? _places : _flushPlaces;
    final moved = spots != _spots;
    _spots = spots;
    if (_pieces.isEmpty) {
      _order = _wanted(const []);
      for (var place = 0; place < CoverCollage.most; place++) {
        _pieces.add(
          _Piece(
            place < _order.length ? _coverOf(_order[place]) : null,
            _shapes[place],
            place,
            _spots,
          ),
        );
      }
    } else if (moved) {
      _aim();
    } else if (!_animate && _ticker.isActive) {
      _run();
    }
  }

  /// Sends every piece to its place, at once with reduced motion.
  void _aim() {
    for (final piece in _pieces) {
      piece.aim(_spots);
    }
    _run();
  }

  void _run() {
    if (!_animate) {
      _ticker.stop();
      _step(double.infinity);
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  /// Lights the cover the pointer is on, or whose song it is on.
  void _point() {
    final cover = _link?.value?.cover;
    final known = _pieces.any((piece) => piece.cover?.key == cover);
    for (final piece in _pieces) {
      final lit = known && cover != null && piece.cover?.key == cover;
      piece.lit.target = lit ? 1 : 0;
      piece.dim.target = known && cover != null && !lit ? 1 : 0;
    }
    if (_pieces.every((piece) => piece.resting)) return;
    _run();
  }

  CollageCover? _coverOf(Object key) {
    for (final cover in widget.covers) {
      if (cover.key == key) return cover;
    }
    return null;
  }

  /// The large cover, then the others in the order they already stand in.
  List<Object> _wanted(List<Object> before) {
    final keys = [for (final cover in widget.covers) cover.key];
    final kept = before.where(keys.contains).toList();
    final all = [...kept, ...keys.where((key) => !kept.contains(key))];
    final lead = widget.lead;
    if (lead != null && all.remove(lead)) all.insert(0, lead);
    return all.take(CoverCollage.most).toList();
  }

  @override
  void didUpdateWidget(CoverCollage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wanted = _wanted(_order);
    for (final piece in _pieces) {
      final key = piece.cover?.key;
      if (key != null) piece.cover = _coverOf(key) ?? piece.cover;
    }
    if (_same(wanted, _order)) return;
    _order = wanted;
    final empty = _pieces
        .where((piece) => piece.cover == null && !piece.leaving)
        .toList();
    for (final piece in _pieces) {
      final key = piece.cover?.key;
      if (key != null && !wanted.contains(key)) piece.leaving = true;
    }
    for (final (place, key) in wanted.indexed) {
      final standing = _pieces
          .where((piece) => piece.cover?.key == key && !piece.leaving)
          .firstOrNull;
      if (standing != null) {
        standing.place = place;
      } else if (empty.isNotEmpty && place != 0) {
        empty.removeAt(0)
          ..cover = _coverOf(key)
          ..place = place;
      } else {
        _pieces.add(
          _Piece(_coverOf(key), _shapes[place], place, _spots, enters: true),
        );
      }
    }
    for (var place = wanted.length; place < CoverCollage.most; place++) {
      if (empty.isEmpty) {
        _pieces.add(_Piece(null, _shapes[place], place, _spots, enters: true));
      } else {
        empty.removeAt(0).place = place;
      }
    }
    for (final piece in empty) {
      piece.leaving = true;
    }
    _aim();
  }

  static bool _same(List<Object> a, List<Object> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _tick(Duration elapsed) {
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _step(seconds.clamp(0, 0.05) / MotionPace.timeScale);
  }

  void _step(double seconds) {
    for (final piece in _pieces) {
      for (final spring in piece.springs) {
        spring.step(seconds);
      }
      piece.outline.value = piece.melt.value.clamp(0.0, 1.0);
    }
    if (_pieces.any(_gone)) {
      _pieces.removeWhere((piece) {
        if (!_gone(piece)) return false;
        piece.outline.dispose();
        return true;
      });
      // Outside a tick a build follows by itself.
      if (_ticker.isActive) setState(() {});
    }
    if (_ticker.isActive && _pieces.every((piece) => piece.resting)) {
      _ticker.stop();
    }
    _pulse.beat();
  }

  static bool _gone(_Piece piece) =>
      piece.leaving && piece.presence.value <= 0.01;

  @override
  void dispose() {
    _link?.removeListener(_point);
    _ticker.dispose();
    _pulse.dispose();
    for (final piece in _pieces) {
      piece.outline.dispose();
    }
    super.dispose();
  }

  /// A cover answers the pointer on a computer, and plays its songs.
  Widget _answering(CollageCover cover, Widget child) {
    final link = _link;
    if (link == null) return child;
    void point(bool on) =>
        CollectionLink.point(link, cover.key, on: on, onCover: true);
    return MouseRegion(
      cursor: cover.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      onEnter: (_) => point(true),
      onExit: (_) => point(false),
      child: GestureDetector(
        // Every song has a row that plays it.
        excludeFromSemantics: true,
        onTap: cover.onTap,
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scroll = HeroScope.maybeOf(context)?.scroll;
    final empty = Theme.of(context).colorScheme.surfaceContainerHigh;
    final repaint = Listenable.merge([_pulse, scroll]);
    final whole = CoverCollage.coverSide(widget.size);
    return SizedBox.square(
      dimension: widget.size,
      child: Flow(
        clipBehavior: Clip.none,
        delegate: _CollageFlow(
          pieces: List.of(_pieces),
          scroll: scroll,
          whole: whole,
          mirrored: Directionality.of(context) == TextDirection.rtl,
          repaint: repaint,
        ),
        children: [
          for (final piece in _pieces)
            ClipPath(
              key: ObjectKey(piece),
              clipper: _PieceClipper(piece, scroll),
              child: SizedBox.square(
                dimension: whole,
                child: piece.cover == null
                    ? ColoredBox(color: empty)
                    : KeyedSubtree(
                        key: ValueKey(piece.cover!.key),
                        child: _answering(
                          piece.cover!,
                          Builder(
                            builder: (context) =>
                                piece.cover!.builder(context, whole),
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

/// How far the pieces have folded into the large one.
double _fold(HeroScroll? scroll) =>
    smooth(segment(scroll?.along ?? 0, 0.3, 0.95));

class _CollageFlow extends FlowDelegate {
  _CollageFlow({
    required this.pieces,
    required this.scroll,
    required this.whole,
    required this.mirrored,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final List<_Piece> pieces;
  final HeroScroll? scroll;
  final double whole;

  /// The header's button moves to the other corner with the reading direction.
  final bool mirrored;

  // Places change when the delegate is built, not while its pieces slide.
  // The large one is painted last, over those that fold under it.
  late final _order = [for (var i = 0; i < pieces.length; i++) i]
    ..sort((a, b) => pieces[b].place.compareTo(pieces[a].place));

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size.square(whole));

  @override
  void paintChildren(FlowPaintingContext context) {
    final size = context.size.shortestSide;
    final unit = size / 412;
    final fold = _fold(scroll);
    for (final i in _order) {
      final piece = pieces[i];
      final large = piece.large;
      final rest = piece.side.value * unit;
      final side =
          (large ? mix(rest, size, fold) : rest * (1 - fold)) *
          (1 + piece.lit.value * (large ? 0.03 : 0.07));
      if (side < 1) continue;
      final start = piece.x.value * unit + rest / 2;
      final x = mix(mirrored ? size - start : start, size / 2, fold);
      final y = mix(piece.y.value * unit + rest / 2, size / 2, fold);
      context.paintChild(
        i,
        opacity: (piece.presence.value * (1 - piece.dim.value * 0.55)).clamp(
          0.0,
          1.0,
        ),
        transform: Matrix4.identity()
          ..translateByDouble(x - side / 2, y - side / 2, 0, 1)
          ..scaleByDouble(side / whole, side / whole, 1, 1),
      );
    }
  }

  @override
  bool shouldRepaint(_CollageFlow oldDelegate) => true;

  @override
  bool shouldRelayout(_CollageFlow oldDelegate) => whole != oldDelegate.whole;
}

class _PieceClipper extends CustomClipper<Path> {
  _PieceClipper(this.piece, this.scroll)
    : large = piece.large,
      super(reclip: Listenable.merge([piece.outline, scroll]));

  final _Piece piece;
  final HeroScroll? scroll;
  final bool large;

  @override
  Path getClip(Size size) {
    final along = scroll?.along ?? 0;
    final melt = piece.outline.value;
    final folded = large ? smooth(segment(along, 0.62, 1)) : 0.0;
    return heroOutline(
      center: size.center(Offset.zero),
      half: size.width / 2,
      top: size.width * 0.135,
      bottom: size.width * 0.135,
      melt: melt > folded ? melt : folded,
      shape: (large && melt < 0.5 ? SoftShape.cookie9 : piece.shape).radii,
      turn: large ? 0 : along * 2.4,
    );
  }

  @override
  bool shouldReclip(_PieceClipper oldClipper) =>
      piece != oldClipper.piece ||
      scroll != oldClipper.scroll ||
      large != oldClipper.large;
}
