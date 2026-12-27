part of 'download_from_sheet.dart';

/// One line of the list: a quality, or an extension that can be added.
class _Line {
  const _Line({
    required this.id,
    required this.title,
    this.words = '',
    this.failed = false,
    this.source,
    required this.icon,
    this.strong = false,
    this.busy = false,
    required this.onTap,
  });

  final String id;
  final String title;
  final String words;

  /// [words] say why it could not be added.
  final bool failed;

  /// The extension whose icon stands before it.
  final String? source;
  final IconData icon;

  /// The one that is usually picked, in the cover's colour.
  final bool strong;
  final bool busy;
  final VoidCallback onTap;
}

/// The list. As it changes, the boxes stay and their words pass through them,
/// one line after the other, towards the side the choice went.
class _Lines extends StatefulWidget {
  const _Lines({
    required this.lines,
    required this.enter,
    required this.way,
    required this.picked,
    this.holdsRoom = false,
    required this.still,
    required this.dense,
  });

  final List<_Line> lines;
  final Animation<double> enter;
  final int way;
  final String? picked;

  /// Whether nobody sees it and it only keeps the card as tall.
  final bool holdsRoom;
  final bool still;
  final bool dense;

  @override
  State<_Lines> createState() => _LinesState();
}

class _LinesState extends State<_Lines> with TickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 560),
  );
  late final _pick = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
  );
  List<_Line> _before = const [];

  static String _names(List<_Line> lines) =>
      lines.map((line) => '${line.id}\t${line.title}').join('\n');

  @override
  void didUpdateWidget(_Lines oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_names(oldWidget.lines) != _names(widget.lines)) {
      _before = oldWidget.lines;
      widget.still ? _turn.value = 1 : unawaited(_turn.forward(from: 0));
    }
    if (widget.picked != null && oldWidget.picked == null) {
      widget.still ? _pick.value = 1 : unawaited(_pick.forward());
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    _pick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([_turn, _pick]),
    builder: (context, _) {
      final now = widget.lines;
      final before = _turn.value == 1 ? now : _before;
      final size = Curves.easeInOutCubicEmphasized.transform(_turn.value);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < math.max(now.length, before.length); i++)
            _row(
              context,
              i,
              before.elementAtOrNull(i),
              now.elementAtOrNull(i),
              here: size,
              lastBefore: i == before.length - 1,
              lastNow: i == now.length - 1,
            ),
        ],
      );
    },
  );

  Widget _row(
    BuildContext context,
    int index,
    _Line? before,
    _Line? now, {
    required double here,
    required bool lastBefore,
    required bool lastNow,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final line = now ?? before!;
    final turning = _turn.value < 1;
    final shown = !turning
        ? 1.0
        : before == null
        ? here
        : now == null
        ? 1 - here
        : 1.0;
    final last = turning
        ? (lastBefore ? 1 - here : 0.0) + (lastNow ? here : 0.0)
        : (lastNow ? 1.0 : 0.0);
    final rest = settingsGroupColor(context);
    Color ground(_Line? line) => line?.strong ?? false ? scheme.primary : rest;
    // The words travel the way the line is read.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final color = turning
        ? Color.lerp(ground(before ?? now), ground(now ?? before), here)!
        : ground(now);

    final picked = widget.picked != null && widget.picked == now?.id;
    final sweep = picked
        ? Curves.easeInOutCubic.transform(_part(_pick.value, 0, .72))
        : 0.0;
    final aside = widget.picked != null && !picked
        ? 1 - .62 * _part(_pick.value, 0, .4)
        : 1.0;

    // Where the words are on their way, one line after the other.
    final at = math.min(index, 3) * .07;
    final leaves = Curves.easeIn.transform(_part(_turn.value, at, at + .26));
    final comes = Curves.easeOutCubic.transform(
      _part(_turn.value, at + .22, at + .78),
    );
    final radius = BorderRadius.vertical(
      top: index == 0 ? ShelfGroup.outer : ShelfGroup.inner,
      bottom: Radius.lerp(ShelfGroup.inner, ShelfGroup.outer, last)!,
    );
    Widget words(_Line line, {required double t, required double from}) =>
        Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(from * (1 - t), 0),
            child: _LineWords(
              line: line,
              dense: widget.dense,
              ink: line.strong ? scheme.onPrimary : null,
              sweep: identical(line, now) ? sweep : 0,
              done: picked ? _part(_pick.value, .3, .8) : 0,
            ),
          ),
        );
    final way = widget.way * (rtl ? -46.0 : 46.0);
    final box = Material(
      key: now == null || widget.holdsRoom
          ? null
          : ValueKey('download-from-${now.id}'),
      color: color,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // The colour that runs through a picked line is the answer.
        splashFactory: line.source == null ? NoSplash.splashFactory : null,
        onTap: now == null || comes < .5 || line.busy || widget.picked != null
            ? null
            : line.onTap,
        child: Stack(
          children: [
            if (sweep > 0)
              Positioned.fill(
                child: CustomPaint(
                  painter: _Sweep(
                    sweep,
                    line.strong
                        ? Color.lerp(scheme.primary, scheme.onSurface, .24)!
                        : scheme.primary,
                    rtl: rtl,
                  ),
                ),
              ),
            if (!turning)
              words(line, t: 1, from: 0)
            else if (now == null)
              words(before!, t: 1 - leaves, from: -way * .7)
            else if (before == null)
              words(now, t: comes, from: way)
            else ...[
              // From the height of the one to that of the other.
              ExcludeSemantics(
                child: Column(
                  children: [
                    for (final (line, part) in [
                      (before, 1 - here),
                      (now, here),
                    ])
                      Align(
                        heightFactor: part,
                        child: words(line, t: 0, from: 0),
                      ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                right: 0,
                child: words(before, t: 1 - leaves, from: -way * .7),
              ),
              Positioned(
                left: 0,
                top: 0,
                right: 0,
                child: words(now, t: comes, from: way),
              ),
            ],
          ],
        ),
      ),
    );
    final there = aside * (before == null || now == null ? shown : 1);
    // As the sheet opens, its lines only fade and rise.
    return AnimatedBuilder(
      animation: widget.enter,
      builder: (_, child) {
        // Those further down come together, or a long list would never end.
        final late = math.min(index, 5) * .07;
        final rises = Curves.easeOutCubic.transform(
          _part(widget.enter.value, .12 + late, .62 + late),
        );
        return Opacity(
          opacity: rises * there,
          child: Transform.translate(
            offset: Offset(0, 34 * (1 - rises)),
            child: child,
          ),
        );
      },
      child: ClipRect(
        clipper: _turn.value < 1 ? null : const _NoClip(),
        child: Align(
          heightFactor: shown,
          alignment: Alignment.topCenter,
          child: Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : ShelfGroup.gap),
            child: box,
          ),
        ),
      ),
    );
  }
}

class _NoClip extends CustomClipper<Rect> {
  const _NoClip();

  @override
  Rect getClip(Size size) => (Offset.zero & size).inflate(60);

  @override
  bool shouldReclip(_NoClip oldClipper) => false;
}

/// The picked line fills from its start, with a round front.
class _Sweep extends CustomPainter {
  const _Sweep(this.t, this.color, {required this.rtl});

  final double t;
  final Color color;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final reach = (size.width + size.height) * t;
    if (rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        0,
        0,
        reach,
        size.height,
        topRight: Radius.circular(size.height / 2),
        bottomRight: Radius.circular(size.height / 2),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Sweep old) =>
      old.t != t || old.color != color || old.rtl != rtl;
}

class _LineWords extends StatelessWidget {
  const _LineWords({
    required this.line,
    required this.dense,
    required this.ink,
    required this.sweep,
    required this.done,
  });

  final _Line line;
  final bool dense;
  final Color? ink;

  /// How much of the box has filled with colour under it.
  final double sweep;

  /// The arrow falls out and a check takes its place.
  final double done;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final over = _part(sweep, .15, .7);
    final strong = Color.lerp(ink ?? scheme.onSurface, scheme.onPrimary, over)!;
    final quiet = Color.lerp(
      ink?.withValues(alpha: .78) ?? scheme.onSurfaceVariant,
      scheme.onPrimary.withValues(alpha: .78),
      over,
    )!;
    final tip = Color.lerp(
      ink ?? scheme.onSurfaceVariant,
      scheme.onPrimary,
      _part(sweep, .6, .9),
    )!;
    final falls = Curves.easeIn.transform(_part(done, 0, .5));
    final lands = Curves.easeOutBack.transform(_part(done, .4, 1));
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: dense ? 58 : 68),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          line.source == null ? 20 : 14,
          dense ? 8 : 10,
          line.source == null ? 20 : 12,
          dense ? 8 : 10,
        ),
        child: Row(
          children: [
            if (line.source case final source?) ...[
              ShelfIconBox(source, size: dense ? 38 : 44),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: dense ? 15 : 16.5,
                      fontWeight: FontWeight.w600,
                      color: strong,
                    ),
                  ),
                  if (line.words.isNotEmpty)
                    Text(
                      line.words,
                      maxLines: line.failed ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: dense ? 13 : 13.5,
                        color: line.failed ? scheme.error : quiet,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            if (line.source != null)
              _Add(busy: line.busy, icon: line.icon)
            else
              SizedBox.square(
                dimension: 24,
                child: Stack(
                  children: [
                    if (falls < 1)
                      Transform.translate(
                        offset: Offset(0, 16 * falls),
                        child: Opacity(
                          opacity: 1 - falls,
                          child: Icon(line.icon, size: 24, color: tip),
                        ),
                      ),
                    if (lands > 0)
                      Transform.scale(
                        scale: lands,
                        child: Icon(Icons.check_rounded, size: 24, color: tip),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Adds an extension, or says that it is on its way.
class _Add extends StatelessWidget {
  const _Add({required this.busy, required this.icon});

  final bool busy;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: 42,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: ShapeDecoration(
              shape: const CircleBorder(),
              color: scheme.secondaryContainer,
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            // Without keys the one that leaves is dropped at once.
            child: busy
                ? Padding(
                    key: const ValueKey('busy'),
                    padding: const EdgeInsets.all(10),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.8,
                      strokeCap: StrokeCap.round,
                      color: scheme.primary,
                    ),
                  )
                : Icon(
                    icon,
                    key: ValueKey(icon),
                    size: 22,
                    color: scheme.onSecondaryContainer,
                  ),
          ),
        ],
      ),
    );
  }
}
