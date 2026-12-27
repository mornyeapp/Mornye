part of 'download_from_sheet.dart';

/// The extensions the song can come from. The fill travels to the one that is
/// chosen; it stands under the list, where the thumb is and nothing moves it.
class _Sources extends StatefulWidget {
  const _Sources({
    required this.sources,
    required this.chosen,
    required this.answers,
    required this.enter,
    required this.still,
    required this.onChosen,
  });

  final List<Extension> sources;
  final int chosen;

  /// Whether the service of an extension is up, null before it was asked.
  final String? Function(Extension) answers;
  final Animation<double> enter;
  final bool still;
  final ValueChanged<int> onChosen;

  @override
  State<_Sources> createState() => _SourcesState();
}

class _SourcesState extends State<_Sources>
    with SingleTickerProviderStateMixin {
  late final _move = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 520),
  );
  final _scroll = ScrollController();
  late int _from = widget.chosen;
  double _pitch = 0;
  int _nameLines = 1;

  /// What each name shrinks to, where a word is a little too long.
  List<double> _fits = const [];

  static const _least = 74.0;
  static const _nameSize = 12.0;
  static const _nameHeight = 1.25;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(jump: true));
  }

  @override
  void didUpdateWidget(_Sources oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chosen == widget.chosen) return;
    _from = oldWidget.chosen;
    widget.still ? _move.value = 1 : unawaited(_move.forward(from: 0));
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  void _show({bool jump = false}) {
    if (!mounted || !_scroll.hasClients) return;
    final place = _scroll.position;
    if (place.maxScrollExtent <= 0) return;
    final to = ((widget.chosen + .5) * _pitch - place.viewportDimension / 2)
        .clamp(0.0, place.maxScrollExtent);
    if (jump || widget.still) return _scroll.jumpTo(to);
    unawaited(
      _scroll.animateTo(
        to,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOutCubicEmphasized,
      ),
    );
  }

  @override
  void dispose() {
    _move.dispose();
    _scroll.dispose();
    super.dispose();
  }

  double _width(BuildContext context, String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: _nameStyle(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  TextStyle? _nameStyle(BuildContext context) =>
      Theme.of(context).textTheme.labelMedium?.copyWith(
        fontSize: _nameSize,
        height: _nameHeight,
        fontWeight: FontWeight.w600,
      );

  /// The room for a name in its tile.
  double get _nameRoom => _pitch - ShelfGroup.gap - 8;

  /// Fades an end only while there is more behind it.
  Shader _ends(Rect rect) {
    final place = _scroll.hasClients ? _scroll.position : null;
    final known = place != null && place.hasContentDimensions;
    double open(double left) => 1 - (left / 24).clamp(0.0, 1.0);
    final first = open(known ? place.extentBefore : 0);
    final last = open(known ? place.extentAfter : 24);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    Color ink(double alpha) => Colors.black.withValues(alpha: alpha);
    return LinearGradient(
      colors: [
        ink(rtl ? last : first),
        ink(1),
        ink(1),
        ink(rtl ? first : last),
      ],
      stops: const [0, .09, .91, 1],
    ).createShader(rect);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final count = widget.sources.length;
      final large = MediaQuery.textScalerOf(context).scale(_nameSize);
      final grows = (large / _nameSize).clamp(1.0, 1.6);
      final fits = (box.maxWidth + ShelfGroup.gap) / count >= _least * grows;
      _pitch = fits
          ? (box.maxWidth + ShelfGroup.gap) / count
          // A part of the next one says that there are more.
          : math.max(82 * grows, (box.maxWidth + ShelfGroup.gap) / 4.5);
      final long = widget.sources.any(
        (source) => _width(context, source.displayName) > _nameRoom,
      );
      _nameLines = long ? 2 : 1;
      _fits = [
        for (final source in widget.sources)
          (_nameRoom /
                  source.displayName
                      .split(' ')
                      .map((word) => _width(context, word))
                      .fold(1.0, math.max))
              .clamp(.82, 1.0),
      ];
      final row = SizedBox(
        width: _pitch * count - ShelfGroup.gap,
        height: math.max(88, 58 + _namesHeight(context)),
        child: AnimatedBuilder(
          animation: widget.enter,
          builder: (_, child) {
            final rises = Curves.easeOutCubic.transform(
              _part(widget.enter.value, .4, .95),
            );
            return Opacity(
              opacity: rises,
              child: Transform.translate(
                offset: Offset(0, 30 * (1 - rises)),
                child: child,
              ),
            );
          },
          child: AnimatedBuilder(animation: _move, builder: _tiles),
        ),
      );
      if (fits) return row;
      return AnimatedBuilder(
        animation: _scroll,
        builder: (context, child) => ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: _ends,
          child: child,
        ),
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          child: row,
        ),
      );
    },
  );

  double _namesHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(_nameSize) *
      _nameHeight *
      _nameLines;

  Widget _tiles(BuildContext context, Widget? _) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final count = widget.sources.length;
    final wide = _pitch - ShelfGroup.gap;
    // The front edge leads and the back one follows, so it stretches.
    final lead = Curves.easeOutCubic.transform(_part(_move.value, 0, .7));
    final tail = Curves.easeInOutCubic.transform(_part(_move.value, .05, 1));
    final onward = widget.chosen >= _from;
    double edge(double t) => (_from + (widget.chosen - _from) * t) * _pitch;
    final start = edge(onward ? tail : lead);
    final end = edge(onward ? lead : tail) + wide;
    return Stack(
      children: [
        for (var i = 0; i < count; i++)
          PositionedDirectional(
            start: i * _pitch,
            width: wide,
            top: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: settingsGroupColor(context),
                borderRadius: BorderRadiusDirectional.horizontal(
                  start: i == 0 ? ShelfGroup.outer : ShelfGroup.inner,
                  end: i == count - 1 ? ShelfGroup.outer : ShelfGroup.inner,
                ),
              ),
            ),
          ),
        PositionedDirectional(
          start: start,
          width: end - start,
          top: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _fill(scheme),
              borderRadius: const BorderRadius.all(ShelfGroup.outer),
            ),
          ),
        ),
        for (final (i, source) in widget.sources.indexed)
          PositionedDirectional(
            start: i * _pitch,
            width: wide,
            top: 0,
            bottom: 0,
            child: _tile(context, i, source, start, end, wide),
          ),
      ],
    );
  }

  Widget _tile(
    BuildContext context,
    int index,
    Extension source,
    double start,
    double end,
    double wide,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final at = index * _pitch;
    final under = ((math.min(end, at + wide) - math.max(start, at)) / wide)
        .clamp(0.0, 1.0);
    final answer = widget.answers(source);
    final words = switch (answer) {
      _ when !source.hasServiceHealth && answer == null => null,
      'online' => context.l10n.extensionHealthServiceOnline,
      'degraded' => context.l10n.extensionHealthServiceDegraded,
      'offline' => context.l10n.extensionHealthServiceOffline,
      _ => context.l10n.extensionHealthServiceUnknown,
    };
    // The icon it reaches gives a little.
    final pop = index == widget.chosen && _move.value < 1
        ? math.sin(_part(_move.value, .35, 1) * math.pi) * .13
        : 0.0;
    final tile = Semantics(
      button: true,
      selected: index == widget.chosen,
      value: words,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: const BorderRadius.all(ShelfGroup.outer),
          onTap: () => widget.onChosen(index),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Transform.scale(
                scale: 1 + pop,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Its service answers after the sheet is up.
                    AnimatedOpacity(
                      duration: widget.still
                          ? Duration.zero
                          : const Duration(milliseconds: 260),
                      opacity: answer == 'offline' ? .4 : 1,
                      child: ShelfIconBox(source.id.toLowerCase(), size: 36),
                    ),
                    PositionedDirectional(
                      end: -7,
                      bottom: -5,
                      child: _Answer(
                        answer,
                        ground: Color.lerp(
                          settingsGroupColor(context),
                          _fill(scheme),
                          under,
                        )!,
                        still: widget.still,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              // The icons stay in line where only some names need two lines.
              Container(
                height: _namesHeight(context),
                alignment: Alignment.topCenter,
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Text(
                  source.displayName,
                  maxLines: _nameLines,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: _nameStyle(context)?.copyWith(
                    fontSize: _nameSize * _fits[index],
                    color: Color.lerp(
                      scheme.onSurfaceVariant,
                      scheme.onSecondaryContainer,
                      under,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return words == null
        ? tile
        : Tooltip(message: words, excludeFromSemantics: true, child: tile);
  }

  /// What travels to the chosen one.
  static Color _fill(ColorScheme scheme) =>
      Color.lerp(scheme.secondaryContainer, scheme.primary, .14)!;
}

/// Says on the corner of an icon whether the service behind it is up: a dot
/// when it is, a sign when something is wrong, nothing before it was asked.
class _Answer extends StatelessWidget {
  const _Answer(this.answer, {required this.ground, required this.still});

  final String? answer;

  /// What the icon stands on; it shows as a ring around the mark.
  final Color ground;
  final bool still;

  static const _room = 20.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final (color, ink, icon) = switch (answer) {
      'online' => (
        dark ? const Color(0xff63d68a) : const Color(0xff1f9d55),
        null,
        null,
      ),
      'degraded' => (
        const Color(0xffffc247),
        const Color(0xff402d00),
        Icons.priority_high_rounded,
      ),
      'offline' => (scheme.error, scheme.onError, Icons.close_rounded),
      _ => (null, null, null),
    };
    return SizedBox.square(
      dimension: _room,
      child: AnimatedSwitcher(
        duration: still ? Duration.zero : const Duration(milliseconds: 320),
        switchInCurve: Curves.easeOutBack,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, shown) =>
            ScaleTransition(scale: shown, child: child),
        child: color == null
            ? const SizedBox.shrink()
            : Center(
                key: ValueKey(answer),
                child: Container(
                  width: icon == null ? 14 : _room,
                  height: icon == null ? 14 : _room,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: ground,
                      width: 2,
                      strokeAlign: BorderSide.strokeAlignInside,
                    ),
                  ),
                  child: icon == null
                      ? null
                      : AppIcon(icon, size: 12, color: ink),
                ),
              ),
      ),
    );
  }
}
