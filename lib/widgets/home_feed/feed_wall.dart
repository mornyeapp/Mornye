import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart'
    show mix, smooth;
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/home_feed/feed_art.dart';
import 'package:mornye/widgets/home_feed/feed_tone.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

/// One piece of a [FeedWall]: a cover, or a bare shape in a colour.
@immutable
class WallPiece {
  const WallPiece({this.item, this.shape, this.color})
    : assert(item != null || shape != null);

  final ExploreItem? item;

  /// What cuts it out; a cover without one keeps its square.
  final SoftShape? shape;

  /// Of a bare shape, and behind a cover until it is there.
  final Color? color;

  bool get bare => item == null;

  /// The covers of [items], each once. People stand in shapes.
  static List<WallPiece> of(Iterable<ExploreItem> items) {
    final seen = <String>{};
    final pieces = <WallPiece>[];
    for (final item in items) {
      final cover = feedCoverOf(item);
      if (cover == null || cover.isEmpty || !seen.add(cover)) continue;
      pieces.add(
        WallPiece(
          item: item,
          shape: item.type == 'artist'
              ? feedPortraits[pieces.length % feedPortraits.length]
              : null,
        ),
      );
      if (pieces.length == _most) break;
    }
    return pieces;
  }

  static const _most = 24;

  @override
  bool operator ==(Object other) =>
      other is WallPiece &&
      other.item == item &&
      other.shape == shape &&
      other.color == color;

  @override
  int get hashCode => Object.hash(item, shape, color);
}

/// The head of a page behind a heading: rows of its covers that pass each
/// other as the page scrolls, under a large title that shrinks into the bar.
class FeedWall extends StatelessWidget {
  const FeedWall({
    super.key,
    required this.title,
    required this.pieces,
    required this.edge,
    this.meta,
    this.action,
    this.turning = false,
  });

  /// The fewest pieces that make a wall.
  static const fewest = 5;

  final String title;
  final List<WallPiece> pieces;
  final double edge;

  /// How much there is, under the title.
  final String? meta;

  /// The page's one main action, a disc that fills its box. It rides along
  /// into the bar.
  final Widget? action;

  /// Whether the bare shapes turn, as while the page is read.
  final bool turning;

  @override
  Widget build(BuildContext context) => SliverLayoutInfoBuilder<double>(
    select: (constraints) => constraints.crossAxisExtent,
    builder: (context, width) {
      final theme = Theme.of(context);
      final top = MediaQuery.paddingOf(context).top;
      final view = MediaQuery.heightOf(context);
      final wide = width >= 640;
      final start = edge + 8;
      final disc = action == null ? 0.0 : (wide ? 76.0 : 66.0);
      final large = _titleOf(
        context,
        width - start * 2 - (disc == 0 ? 0 : disc + 12),
        wide: wide,
      );
      final small = theme.textTheme.bodyLarge!.copyWith(
        fontWeight: FontWeight.w600,
        color: theme.colorScheme.onSurfaceVariant,
      );
      final scaler = MediaQuery.textScalerOf(context);
      final words =
          large.height + (meta == null ? 0 : scaler.scale(16) * 1.4 + 4);
      final least = top + kToolbarHeight;
      return SliverPersistentHeader(
        pinned: true,
        delegate: _WallDelegate(
          title: title,
          pieces: pieces,
          meta: meta,
          width: width,
          start: start,
          titleStyle: large.style,
          titleHeight: large.height,
          oneLine: large.lines == 1,
          metaStyle: small,
          surface: theme.colorScheme.surface,
          side: wide ? 148 : 116,
          action: action,
          disc: disc,
          turning: turning,
          minExtent: least,
          maxExtent: math.max(
            least + words + 24,
            top + math.min(wide ? 330.0 : 306.0, view * 0.4) + words - 40,
          ),
        ),
      );
    },
  );

  /// The title as large as it can be on one line, else on two.
  ({TextStyle style, double height, int lines}) _titleOf(
    BuildContext context,
    double width, {
    required bool wide,
  }) {
    final theme = Theme.of(context);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    final base = theme.textTheme.displaySmall!.copyWith(
      fontWeight: FontWeight.w700,
      height: 1.1,
      color: theme.colorScheme.onSurface,
    );
    final steps = wide
        ? const [(64.0, 1), (56.0, 1), (48.0, 1), (48.0, 2), (40.0, 2)]
        : const [(46.0, 1), (41.0, 1), (36.0, 1), (36.0, 2), (30.0, 2)];
    late TextStyle style;
    var lines = 2;
    void measure(double size, int most) {
      style = base.copyWith(fontSize: size, letterSpacing: size * -0.025);
      painter
        ..maxLines = most
        ..text = TextSpan(text: title, style: style)
        ..layout(maxWidth: math.max(0, width));
      lines = painter.computeLineMetrics().length;
    }

    for (final (size, most) in steps) {
      measure(size, most);
      // No word is cut in two either.
      if (!painter.didExceedMaxLines && painter.minIntrinsicWidth <= width) {
        break;
      }
    }
    final longest = painter.minIntrinsicWidth;
    if (longest > width && width > 0) {
      final (size, most) = steps.last;
      measure(math.max(16, size * width / longest - 0.5), most);
    }
    final height = painter.height;
    painter.dispose();
    return (style: style, height: height, lines: lines);
  }
}

class _WallDelegate extends SliverPersistentHeaderDelegate {
  const _WallDelegate({
    required this.title,
    required this.pieces,
    required this.meta,
    required this.width,
    required this.start,
    required this.titleStyle,
    required this.titleHeight,
    required this.oneLine,
    required this.metaStyle,
    required this.surface,
    required this.side,
    required this.action,
    required this.disc,
    required this.turning,
    required this.minExtent,
    required this.maxExtent,
  });

  final String title;
  final List<WallPiece> pieces;
  final String? meta;
  final double width;
  final double start;
  final TextStyle titleStyle;
  final double titleHeight;
  final bool oneLine;
  final TextStyle metaStyle;
  final Color surface;
  final double side;
  final Widget? action;

  /// The side of [action] at rest, 0 without one.
  final double disc;
  final bool turning;

  @override
  final double minExtent;
  @override
  final double maxExtent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool _) =>
      _Wall(head: this, shrink: shrinkOffset.clamp(0, maxExtent - minExtent));

  @override
  bool shouldRebuild(_WallDelegate old) =>
      title != old.title ||
      meta != old.meta ||
      width != old.width ||
      start != old.start ||
      titleStyle != old.titleStyle ||
      metaStyle != old.metaStyle ||
      surface != old.surface ||
      side != old.side ||
      action != old.action ||
      disc != old.disc ||
      turning != old.turning ||
      minExtent != old.minExtent ||
      maxExtent != old.maxExtent ||
      !listEquals(pieces, old.pieces);
}

class _Wall extends StatefulWidget {
  const _Wall({required this.head, required this.shrink});

  final _WallDelegate head;
  final double shrink;

  double get along => shrink / (head.maxExtent - head.minExtent);
  double get covered => smooth((along - 0.3) / 0.55);

  @override
  State<_Wall> createState() => _WallState();
}

class _WallState extends State<_Wall> {
  static const _gap = 8.0;

  /// The covers keep their widgets while the page scrolls.
  List<Widget> _tiles = const [];
  List<bool> _turns = const [];
  int _perRow = 0;
  int _rows = 0;
  Animation<double>? _entrance;
  final _turn = DecorativePhase(const Duration(seconds: 14));

  /// Rolls the action's disc on its way.
  final _scroll = HeroScroll();

  @override
  void initState() {
    super.initState();
    _lay();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _entrance =
        MaterialMotionScope.allows(
          context,
          MaterialMotionTier.mid,
          MotionArea.pages,
        )
        ? ModalRoute.of(context)?.animation
        : null;
    _syncTurn();
  }

  void _syncTurn() {
    final turns =
        widget.head.turning &&
        widget.covered < 1 &&
        _turns.contains(true) &&
        MaterialMotionScope.allows(
          context,
          MaterialMotionTier.high,
          MotionArea.pictures,
        ) &&
        TickerMode.valuesOf(context).enabled;
    turns ? _turn.start() : _turn.stop();
  }

  @override
  void dispose() {
    _turn.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_Wall oldWidget) {
    super.didUpdateWidget(oldWidget);
    final (now, old) = (widget.head, oldWidget.head);
    final changed =
        now.width != old.width ||
        now.side != old.side ||
        now.maxExtent != old.maxExtent ||
        !listEquals(now.pieces, old.pieces);
    if (changed) _lay();
    if (changed ||
        now.turning != old.turning ||
        (widget.covered < 1) != (oldWidget.covered < 1)) {
      _syncTurn();
    }
  }

  void _lay() {
    final WallPiecesOf(:perRow, :rows, :pieces) = WallPiecesOf(
      widget.head.pieces,
      width: widget.head.width,
      height: widget.head.maxExtent,
      side: widget.head.side,
      gap: _gap,
    );
    _perRow = perRow;
    _rows = rows;
    _turns = [for (final piece in pieces) piece.bare];
    _tiles = [
      for (final piece in pieces)
        RepaintBoundary(
          child: _Piece(piece: piece, side: widget.head.side),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final head = widget.head;
    final shrink = widget.shrink;
    final extent = head.maxExtent - shrink;
    final along = widget.along;
    final top = head.minExtent - kToolbarHeight;
    final surface = head.surface;
    final covered = widget.covered;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: statusIconsOver(surface),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (covered < 1)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        // They end where the fade has covered them.
                        height: extent * 0.86,
                        // The tiles already have their own paint boundaries.
                        child: Flow.unwrapped(
                          delegate: _WallFlow(
                            perRow: _perRow,
                            rows: _rows,
                            side: head.side,
                            gap: _gap,
                            shrink: shrink,
                            turns: _turns,
                            entrance: _entrance,
                            turn: _turn,
                          ),
                          children: _tiles,
                        ),
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: feedFade(
                          surface,
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          from: 0.16,
                          to: 0.84,
                        ),
                      ),
                    ),
                    if (covered > 0)
                      ColoredBox(color: surface.withValues(alpha: covered)),
                  ],
                ),
              ),
            ),
          ),
          // The clock and the back button read on any cover.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: math.min(extent, top + 72),
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: feedFade(
                    surface.withValues(alpha: 0.72),
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                  ),
                ),
              ),
            ),
          ),
          // What scrolls under the bar fades out below it.
          if (covered >= 1)
            Positioned(
              left: 0,
              right: 0,
              top: extent,
              height: 18,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: feedFade(
                      surface,
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                    ),
                  ),
                ),
              ),
            ),
          ..._words(context, extent, along),
          if (head.action case final action?) _disc(context, action, along),
          PositionedDirectional(
            start: _backStart(context),
            top: top,
            height: kToolbarHeight,
            width: BarBackButton.slotWidth(context),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: BarBackButton(
                scheme: Theme.of(context).colorScheme,
                onPressed: () => Navigator.pop(context),
                leavesPage: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static double _backStart(BuildContext context) => math.max(
    0,
    DesktopWindowButtonRoom.leadingOf(context) - detailHeaderEdgeInset(context),
  );

  /// The height of the line under the title and the gap over it.
  double _metaOf(BuildContext context) => widget.head.meta == null
      ? 0
      : MediaQuery.textScalerOf(context).scale(16) * 1.4 + 4;

  Widget _disc(BuildContext context, Widget action, double along) {
    final head = widget.head;
    const docked = 46.0;
    final way = smooth((along - 0.15) / 0.85);
    _scroll.update(along: along, ride: way, roll: along * 2.4);
    final side = mix(head.disc, docked, way);
    final edge = detailHeaderEdgeInset(context) + 5;
    final room = DesktopWindowButtonRoom.trailingOf(context);
    final middle = 14 + (_metaOf(context) + head.titleHeight) / 2;
    return PositionedDirectional(
      end: mix(head.start, math.max(edge, room + 8), way),
      bottom: mix(middle, kToolbarHeight / 2, way) - side / 2,
      width: side,
      height: side,
      child: HeroScope(place: HeroPlace.corner, scroll: _scroll, child: action),
    );
  }

  List<Widget> _words(BuildContext context, double extent, double along) {
    final head = widget.head;
    final docked = _backStart(context) + BarBackButton.slotWidth(context) + 4;
    final meta = head.meta;
    final under = _metaOf(context);
    // Its lines were measured without the room of the action.
    final beside = head.disc == 0 ? 0.0 : head.disc + 12;
    final size = head.titleStyle.fontSize!;
    const bar = 20.0;
    final travels = head.oneLine;
    final gone = travels ? 1.0 : 1 - smooth((along - 0.3) / 0.4);
    final way = travels ? smooth((along - 0.15) / 0.85) : 0.0;
    final middle = mix(
      14 + under + head.titleHeight / 2,
      kToolbarHeight / 2,
      way,
    );
    return [
      if (gone > 0)
        PositionedDirectional(
          start: mix(head.start, docked, way),
          // As wide as it was measured, however small it is drawn.
          width: head.width - head.start * 2 - beside,
          bottom: middle - head.titleHeight / 2,
          child: Opacity(
            opacity: gone,
            child: Transform.scale(
              scale: mix(1, bar / size, way),
              alignment: AlignmentDirectional.centerStart.resolve(
                Directionality.of(context),
              ),
              child: Semantics(
                header: true,
                child: Text(
                  head.title,
                  maxLines: travels ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: head.titleStyle,
                ),
              ),
            ),
          ),
        ),
      if (!travels && along > 0.6)
        PositionedDirectional(
          start: docked,
          end: beside == 0 ? 16 : 72,
          bottom: 0,
          height: kToolbarHeight,
          child: ExcludeSemantics(
            child: Opacity(
              opacity: smooth((along - 0.6) / 0.4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  head.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: head.titleStyle.copyWith(
                    fontSize: bar,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            ),
          ),
        ),
      if (meta != null && along < 0.5)
        PositionedDirectional(
          start: head.start,
          end: head.start + beside,
          bottom: 14,
          child: Opacity(
            opacity: 1 - smooth(along / 0.5),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.bottomStart,
              child: AnimatedOpacity(
                opacity: meta.isEmpty ? 0 : 1,
                duration: _fadeOf(context),
                child: Text(meta, maxLines: 1, style: head.metaStyle),
              ),
            ),
          ),
        ),
    ];
  }
}

/// How many pieces a wall this large takes, and which: every row goes on
/// where the last one ended, so neighbours differ.
class WallPiecesOf {
  factory WallPiecesOf(
    List<WallPiece> own, {
    required double width,
    required double height,
    required double side,
    required double gap,
  }) {
    // One more at either end, for the way the rows go.
    final perRow = (width / (side + gap)).ceil() + 2;
    final rows = ((height * 0.84 + side * _above) / (side + gap)).ceil();
    return WallPiecesOf._(perRow, rows, [
      if (own.isNotEmpty)
        for (var row = 0; row < rows; row++)
          for (var i = 0; i < perRow; i++)
            own[(row * _stepOf(own.length, perRow) + i) % own.length],
    ]);
  }

  const WallPiecesOf._(this.perRow, this.rows, this.pieces);

  final int perRow;
  final int rows;
  final List<WallPiece> pieces;

  /// How much of the first row is out of sight, of its side.
  static const _above = 0.3;

  /// Where rows of fewer pieces than they need start after each other, so
  /// that the same cover never stands under itself.
  static int _stepOf(int own, int perRow) =>
      perRow % own == 0 ? perRow + math.max(1, own ~/ 2) : perRow;
}

class _WallFlow extends FlowDelegate {
  _WallFlow({
    required this.perRow,
    required this.rows,
    required this.side,
    required this.gap,
    required this.shrink,
    required this.turns,
    required this.entrance,
    required this.turn,
  }) : super(repaint: Listenable.merge([entrance, turn]));

  final int perRow;
  final int rows;
  final double side;
  final double gap;
  final double shrink;
  final List<bool> turns;

  /// The page coming in, which the rows come in with from both sides.
  final Animation<double>? entrance;

  /// One whole turn of the bare shapes.
  final DecorativePhase turn;

  /// Where each row starts, of a piece's side.
  static const _starts = [0.42, 0.86, 0.16, 0.6];

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size.square(side));

  @override
  void paintChildren(FlowPaintingContext context) {
    final step = side + gap;
    final coming = 1 - Curves.easeOutCubic.transform(entrance?.value ?? 1);
    final height = context.size.height;
    for (var i = 0; i < context.childCount; i++) {
      final row = i ~/ perRow;
      final way = row.isEven ? -1 : 1;
      final along = way * (shrink * 0.3 - coming * 150);
      final x =
          (i % perRow - 1) * step +
          (0.5 - _starts[row % _starts.length]) * side +
          along;
      final y = row * step - side * WallPiecesOf._above - shrink * 0.42;
      if (x > context.size.width || x < -side || y > height || y < -side) {
        continue;
      }
      final matrix = Matrix4.translationValues(x, y, 0);
      if (turns[i]) {
        matrix
          ..translateByDouble(side / 2, side / 2, 0, 1)
          ..rotateZ(i * 0.7 + along * 0.009 + way * turn.value * math.pi * 2)
          ..translateByDouble(-side / 2, -side / 2, 0, 1);
      }
      context.paintChild(i, transform: matrix);
    }
  }

  @override
  bool shouldRepaint(_WallFlow old) =>
      shrink != old.shrink ||
      side != old.side ||
      perRow != old.perRow ||
      rows != old.rows ||
      entrance != old.entrance ||
      !listEquals(turns, old.turns);

  @override
  bool shouldRelayout(_WallFlow old) => side != old.side;
}

/// How long what comes in late takes to show.
Duration _fadeOf(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : MotionPace.duration(const Duration(milliseconds: 420));

class _Piece extends StatefulWidget {
  const _Piece({required this.piece, required this.side});

  final WallPiece piece;
  final double side;

  @override
  State<_Piece> createState() => _PieceState();
}

class _PieceState extends State<_Piece> {
  /// The entry this place had before.
  ExploreItem? _before;

  @override
  void didUpdateWidget(_Piece oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.piece.item;
    if (before?.id != widget.piece.item?.id) _before = before;
  }

  @override
  Widget build(BuildContext context) {
    final _Piece(:piece, :side) = widget;
    final item = piece.item;
    final shape = piece.shape;
    final inside = item == null
        ? ColoredBox(
            color:
                piece.color ??
                Theme.of(context).colorScheme.surfaceContainerHighest,
            child: SizedBox.square(dimension: side),
          )
        : FeedArt(
            item: item,
            width: side,
            fill: piece.color,
            meanwhile: _before == null || piece.color != null
                ? null
                : feedCoverOf(_before!),
          );
    // A cover that comes in for a bare shape grows into its place. One that
    // comes in for another cover fades over it.
    final grows = piece.color != null;
    return AnimatedSwitcher(
      duration: _fadeOf(context),
      switchInCurve: grows ? Curves.easeOutBack : Curves.easeOut,
      // The old cover stays whole until the new one has covered it.
      switchOutCurve: grows ? Curves.linear : const Threshold(0),
      transitionBuilder: (child, value) => grows
          ? ScaleTransition(scale: value, child: child)
          : FadeTransition(opacity: value, child: child),
      child: KeyedSubtree(
        key: ValueKey(item?.id),
        child: shape == null
            ? ClipRRect(borderRadius: BorderRadius.circular(18), child: inside)
            : ClipPath(clipper: FeedPortraitClipper(shape), child: inside),
      ),
    );
  }
}
