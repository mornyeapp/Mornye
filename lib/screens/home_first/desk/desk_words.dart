import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/home_first/home_first_parts.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/expressive_actions.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';

/// Every text the heading and the line may show, so that both keep their
/// size and their room as they change.
typedef DeskTexts = ({List<String> titles, List<String> lines});

/// What stands beside a computer's places: the heading, the line for the lit
/// place, and the buttons. A part that goes keeps its room.
class HomeFirstDeskWords extends StatelessWidget {
  const HomeFirstDeskWords({
    super.key,
    required this.fontSize,
    required this.narrow,
    required this.room,
    required this.texts,
    required this.title,
    required this.line,
    required this.lineIcon,
    required this.chosen,
    required this.live,
    required this.wordsIn,
    required this.buttonsIn,
    required this.offers,
    required this.lead,
    required this.others,
    required this.listen,
    required this.reading,
    required this.progress,
    required this.hint,
  });

  final double fontSize;
  final bool narrow;

  /// The height there is; with less than it needs the words draw together.
  final double room;
  final DeskTexts texts;
  final (String, String) title;
  final (String, String) line;
  final IconData? lineIcon;

  /// Whether Enter does what the line says rather than the first button.
  final bool chosen;

  /// Whether a new heading is said at once.
  final bool live;
  final bool wordsIn;
  final bool buttonsIn;

  /// Whether [lead] and [others] can be pressed now.
  final bool offers;
  final ExpressiveAction lead;
  final List<ExpressiveAction> others;

  /// Plays what was read so far, in the place of [lead].
  final ExpressiveAction? listen;
  final bool reading;
  final double? progress;
  final String? hint;

  static const _titleScale = 1.12;
  static const _lowScale = 1.15;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        _build(context, constraints.maxWidth.floorToDouble()),
  );

  /// Text is smaller, and the two buttons share a row, in a [low] window.
  Widget _build(BuildContext context, double width, {bool low = false}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final measure = _Measure(context);

    final titleStyle = theme.textTheme.displaySmall!.copyWith(
      color: scheme.onSurface,
      fontWeight: FontWeight.w700,
      height: 1.04,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final bodyStyle = theme.textTheme.bodyLarge!.copyWith(
      fontSize: 16.5,
      height: 1.35,
      fontWeight: FontWeight.w500,
    );
    final titleScaler = scaler.clamp(maxScaleFactor: _titleScale);
    TextStyle titled(double size) => titleStyle.copyWith(
      fontSize: size,
      letterSpacing: size * (narrow ? -.02 : -.034),
    );
    double sizeFor(double most) {
      for (var size = most; size > 20; size -= 1) {
        if (texts.titles.every(
          (text) => measure.fits(text, titled(size), titleScaler, width),
        )) {
          return size;
        }
      }
      return 20;
    }

    // Beside the icon and the key, on one row if a little smaller will do.
    final lineWidth = width - 32 - _KeyCap.width;
    final lineStyle = [for (var size = 16.5; size >= 14; size -= .5) size]
        .map((size) => bodyStyle.copyWith(fontSize: size))
        .firstWhere(
          (style) => texts.lines.every(
            (text) => measure.width(text, style, scaler) <= lineWidth,
          ),
          orElse: () => bodyStyle,
        );
    final lineRows = texts.lines
        .map((text) => measure.rows(text, lineStyle, scaler, lineWidth))
        .fold(1, math.max);
    final lineRow = scaler.scale(lineStyle.fontSize!) * lineStyle.height!;
    final lineRoom = math.max(28.0, (lineRow * lineRows).ceilToDouble());
    final hint = this.hint;
    final hintStyle = theme.textTheme.bodyMedium!.copyWith(
      fontSize: 13.5,
      color: scheme.onSurfaceVariant,
    );
    final leadHeight = math.max(56.0, scaler.scale(16.5) * 1.3 + 26);
    final pair = _DeskPair.measured(
      context,
      measure,
      others,
      low ? double.infinity : width,
    );

    // The words draw together, and lose the hint, before they have to scroll.
    var size = sizeFor(fontSize);
    double titleRoom(double size) =>
        titleScaler.scale(size) * 1.04 * (narrow ? 1 : 2);
    if (narrow) {
      // One line where every heading fits on one.
      final most = texts.titles
          .map((text) => measure.width(text, titled(size), titleScaler))
          .fold(0.0, math.max);
      if (most > width) size = math.max(20, size * width / most * .99);
    }
    final buttons = leadHeight + 8 + pair.height;
    final hintRoom = hint == null || narrow
        ? 0.0
        : 18 + measure.height(hint, hintStyle, scaler, width - 26);
    // A line that may need two rows takes them from the room under it.
    final below = math.max(16.0, (narrow ? 22.0 : 32.0) + 28 - lineRoom);
    var (gap, wide) = narrow ? (6.0, below) : (16.0, below);
    var showsHint = hintRoom > 0;
    if (!narrow &&
        titleRoom(size) + gap + lineRoom + wide + buttons + hintRoom > room) {
      size = math.min(size, 34);
      (gap, wide) = (10, math.min(wide, 16));
      final words = titleRoom(size) + gap + lineRoom + wide + buttons;
      showsHint = words + hintRoom <= room;
      if (words > room && !low) {
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: _lowScale,
          child: Builder(
            builder: (context) => _build(context, width, low: true),
          ),
        );
      }
    }

    final fade = AppMotion.effectsFast(context, homeFirstStill);
    final block = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HomeFirstArrive(
          shown: wordsIn,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: titleRoom(size)),
                child: Align(
                  alignment: AlignmentDirectional.bottomStart,
                  heightFactor: 1,
                  child: HomeFirstSwap(
                    key: const ValueKey('home-first-title'),
                    alignment: AlignmentDirectional.bottomStart,
                    child: Semantics(
                      key: ValueKey(title.$1),
                      header: true,
                      liveRegion: live,
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: _titleScale,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: narrow
                                ? width
                                : measure.balanced(
                                    title.$2,
                                    titled(size),
                                    titleScaler,
                                    width,
                                  ),
                          ),
                          child: RollingCountText(
                            title.$2,
                            style: titled(size),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: gap),
              SizedBox(
                height: lineRoom,
                child: HomeFirstSwap(
                  key: const ValueKey('home-first-line'),
                  alignment: AlignmentDirectional.topStart,
                  child: Row(
                    key: ValueKey(line.$1),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (lineIcon != null) ...[
                        SizedBox(
                          height: math.max(24, lineRow),
                          child: Icon(
                            lineIcon,
                            size: 22,
                            fill: 1,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Flexible(
                        child: RollingCountText(
                          line.$2,
                          maxLines: lineRows,
                          overflow: TextOverflow.ellipsis,
                          style: lineStyle.copyWith(
                            color: chosen
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      _KeyCap(shown: chosen, ink: scheme.onSurface),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: wide),
        HomeFirstArrive(
          shown: buttonsIn,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _InPlace(
                height: leadHeight,
                child: listen != null
                    ? _DeskLead(
                        key: const ValueKey('home-first-listen'),
                        action: listen!,
                        height: leadHeight,
                        cap: _DeskLead._fits(context, measure, listen!, width)
                            ? true
                            : null,
                      )
                    : offers
                    ? _DeskLead(
                        key: const ValueKey('home-first-lead'),
                        action: lead,
                        height: leadHeight,
                        cap: _DeskLead._fits(context, measure, lead, width)
                            ? !chosen
                            : null,
                      )
                    : null,
              ),
              const SizedBox(height: 8),
              _InPlace(
                height: pair.height,
                child: reading
                    ? Padding(
                        key: const ValueKey('home-first-progress'),
                        padding: const EdgeInsets.only(top: 12),
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: AppProgressIndicator.linear(value: progress),
                        ),
                      )
                    : offers
                    ? pair
                    : null,
              ),
              if (showsHint)
                AnimatedOpacity(
                  opacity: offers ? 1 : 0,
                  duration: fade.duration,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Row(
                      children: [
                        Icon(
                          Icons.download,
                          size: 17,
                          fill: 1,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 9),
                        Expanded(child: Text(hint!, style: hintStyle)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    return block;
  }
}

/// Fades one part into another without moving what is under them.
class _InPlace extends StatelessWidget {
  const _InPlace({required this.height, required this.child});

  final double height;
  final Widget? child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: HomeFirstSwap(
      alignment: Alignment.center,
      child: child ?? const SizedBox.expand(key: ValueKey('nothing')),
    ),
  );
}

/// The page's one large button, with the key that does the same.
class _DeskLead extends StatelessWidget {
  const _DeskLead({
    super.key,
    required this.action,
    required this.height,
    required this.cap,
  });

  final ExpressiveAction action;
  final double height;

  /// Whether the key shows, null where only the label has room.
  final bool? cap;

  static TextStyle _style(BuildContext context) => Theme.of(context)
      .textTheme
      .titleMedium!
      .copyWith(fontSize: 16.5, fontWeight: FontWeight.w700);

  /// Whether [action] has room for the key in a button [width] wide.
  static bool _fits(
    BuildContext context,
    _Measure measure,
    ExpressiveAction action,
    double width,
  ) =>
      measure.width(
            action.label,
            _style(context),
            MediaQuery.textScalerOf(context),
          ) +
          33 +
          _KeyCap.width +
          36 <=
      width;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExpressiveButton(
      onPressed: action.onTap,
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size.fromHeight(height)),
        maximumSize: WidgetStatePropertyAll(Size.fromHeight(height)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18),
        ),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        textStyle: WidgetStatePropertyAll(_style(context)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(action.icon, size: 22, fill: 1, color: scheme.onPrimary),
          const SizedBox(width: 11),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(action.label, maxLines: 1),
            ),
          ),
          if (cap case final shown?)
            _KeyCap(shown: shown, ink: scheme.onPrimary),
        ],
      ),
    );
  }
}

/// The Enter key, beside what it does now.
class _KeyCap extends StatelessWidget {
  const _KeyCap({required this.shown, required this.ink});

  final bool shown;
  final Color ink;

  /// With the gap before it.
  static const width = 26.0 + _gap;
  static const _gap = 11.0;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.effectsFast(context, homeFirstStill);
    return AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: motion.duration,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: _gap),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: ink.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(8),
          ),
          child: SizedBox(
            width: 26,
            height: 24,
            child: Icon(Icons.keyboard_return, size: 16, color: ink),
          ),
        ),
      ),
    );
  }
}

/// Two joined buttons, each as wide as its words need, or one over the other
/// where the words do not fit side by side.
class _DeskPair extends StatelessWidget {
  const _DeskPair._({
    required this.actions,
    required this.widths,
    required this.stacked,
    required this.line,
  }) : super(key: const ValueKey('home-first-pair'));

  factory _DeskPair.measured(
    BuildContext context,
    _Measure measure,
    List<ExpressiveAction> actions,
    double width,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final widths = [
      for (final action in actions)
        measure.width(action.label, _style(context), scaler) + _around,
    ];
    final whole = widths.fold(0.0, (sum, width) => sum + width);
    return _DeskPair._(
      actions: actions,
      widths: widths,
      stacked: actions.length > 1 && whole + _gap > width,
      line: math.max(44, scaler.scale(14.5) * 1.3 + 18),
    );
  }

  final List<ExpressiveAction> actions;
  final List<double> widths;
  final bool stacked;
  final double line;

  static const _gap = 3.0;

  /// The icon, its gap and the ends of a button.
  static const _around = 20.0 + 9 + 2 * 10 + 2;

  double get height =>
      stacked ? line * actions.length + _gap * (actions.length - 1) : line;

  static TextStyle _style(BuildContext context) => Theme.of(
    context,
  ).textTheme.labelLarge!.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final round = Radius.circular(line / 2);
    const inner = Radius.circular(8);
    final ink = Theme.of(context).colorScheme.onSecondaryContainer;
    final buttons = [
      for (final (index, action) in actions.indexed)
        ExpressiveButton(
          key: ValueKey(action.icon.codePoint),
          tonal: true,
          onPressed: action.onTap,
          style: ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size.fromHeight(line)),
            maximumSize: WidgetStatePropertyAll(Size.fromHeight(line)),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 10),
            ),
            textStyle: WidgetStatePropertyAll(_style(context)),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: _corners(index, round, inner),
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(action.icon, size: 20, fill: 1, color: ink),
              const SizedBox(width: 9),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(action.label, maxLines: 1),
                ),
              ),
            ],
          ),
        ),
    ];
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _gap,
        children: [
          for (final button in buttons) SizedBox(height: line, child: button),
        ],
      );
    }
    return Row(
      spacing: _gap,
      children: [
        for (final (index, button) in buttons.indexed)
          Expanded(flex: widths[index].round(), child: button),
      ],
    );
  }

  BorderRadiusGeometry _corners(int index, Radius round, Radius inner) {
    final first = index == 0 ? round : inner;
    final last = index == actions.length - 1 ? round : inner;
    return stacked
        ? BorderRadius.vertical(top: first, bottom: last)
        : BorderRadiusDirectional.horizontal(start: first, end: last);
  }
}

/// Text sizes, kept while the words are built again for every count.
class _Measure {
  _Measure(BuildContext context)
    : _direction = Directionality.of(context),
      _locale = Localizations.maybeLocaleOf(context);

  final TextDirection _direction;
  final Locale? _locale;

  static final _sizes = <Object, (double, double, double, int)>{};

  /// The width, height, widest word and lines of [text].
  (double, double, double, int) _of(
    String text,
    TextStyle style,
    TextScaler scaler,
    double width,
  ) {
    final key = (text, style, scaler, width, _direction, _locale);
    if (_sizes[key] case final known?) return known;
    if (_sizes.length > 400) _sizes.clear();
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: _direction,
      textScaler: scaler,
      locale: _locale,
    )..layout(maxWidth: math.max(0, width));
    final size = (
      painter.width,
      painter.height,
      painter.minIntrinsicWidth,
      painter.computeLineMetrics().length,
    );
    painter.dispose();
    return _sizes[key] = size;
  }

  double width(String text, TextStyle style, TextScaler scaler) =>
      _of(text, style, scaler, double.infinity).$1;

  double height(String text, TextStyle style, TextScaler scaler, double room) =>
      _of(text, style, scaler, room).$2;

  int rows(String text, TextStyle style, TextScaler scaler, double room) =>
      _of(text, style, scaler, room).$4;

  /// The width in which two lines of [text] are about as long.
  double balanced(
    String text,
    TextStyle style,
    TextScaler scaler,
    double room,
  ) {
    if (_of(text, style, scaler, room).$4 != 2) return room;
    var (low, high) = (room / 2, room);
    while (high - low > 4) {
      final width = (low + high) / 2;
      final (_, _, word, lines) = _of(text, style, scaler, width);
      lines <= 2 && word <= width ? high = width : low = width;
    }
    return high;
  }

  /// Whether [text] stays on two lines without a broken word.
  bool fits(String text, TextStyle style, TextScaler scaler, double room) {
    final (_, _, word, lines) = _of(text, style, scaler, room);
    return lines <= 2 && word <= room;
  }
}
