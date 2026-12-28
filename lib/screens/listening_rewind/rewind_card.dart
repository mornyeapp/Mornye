import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/screens/listening_rewind/rewind_page.dart';
import 'package:mornye/screens/listening_rewind/rewind_route.dart';
import 'package:mornye/screens/listening_rewind/rewind_share.dart'
    show periodWord;
import 'package:mornye/screens/listening_rewind/rewind_story.dart'
    show listeningRewindPeriodLabel;
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/on_screen_listener.dart';
import 'package:mornye/widgets/settings_reveal_group.dart'
    show SettingsRevealSlot;

/// How a Rewind's card is set.
enum RewindCardForm {
  /// The year's invitation in December.
  big,

  /// The same card once its story has been opened.
  slim,

  /// The four-weekly invitation.
  low,

  /// One of the periods side by side on the listening statistics.
  tile,
}

typedef _Line = ({Offset at, double size, double width, int lines});

/// Where a card's number, words and button stand, for one form and width.
class _CardLayout {
  const _CardLayout({
    required this.height,
    required this.digit,
    required this.step,
    required this.first,
    required this.title,
    this.detail,
    this.play,
    this.playLabel = false,
    this.centered = false,
    this.playOnHover = false,
  });

  factory _CardLayout.of(RewindCardForm form, double width, int digits) {
    switch (form) {
      case RewindCardForm.big when width >= 900:
        return _CardLayout(
          height: 176,
          digit: 190,
          step: 118,
          first: const Offset(85, 88),
          title: (
            at: const Offset(532, 66),
            size: 31,
            width: width - 720,
            lines: 2,
          ),
          detail: (
            at: const Offset(532, 108),
            size: 16.5,
            width: width - 720,
            lines: 2,
          ),
          play: Rect.fromCenter(
            center: Offset(width - 94, 88),
            width: 128,
            height: 56,
          ),
          playLabel: true,
        );
      case RewindCardForm.big when width >= 680:
        final digit = math.min(198.0, width * .256);
        final from = digit * .622 * 4 + 50;
        return _CardLayout(
          height: 190,
          digit: digit,
          step: digit * .622,
          first: Offset(digit * .425, 95),
          title: (
            at: Offset(from, 62),
            size: 26,
            width: width - from - 20,
            lines: 3,
          ),
          play: Rect.fromCenter(
            center: Offset(width - 54, 136),
            width: 64,
            height: 64,
          ),
        );
      case RewindCardForm.big:
        final step = math.min(69.5, (width - 102) / 4);
        return _CardLayout(
          height: 164,
          digit: step * 1.61,
          step: step,
          first: Offset(16 + step * .5, 109),
          title: (
            at: const Offset(20, 28),
            size: 17.5,
            width: width - 40,
            lines: 1,
          ),
          play: Rect.fromCenter(
            center: Offset(width - 46, 118),
            width: 56,
            height: 56,
          ),
        );
      case RewindCardForm.slim:
        final wide = width >= 900;
        final step = math.min(wide ? 38.0 : 37.5, (width - 180) / 4);
        final height = wide ? 72.0 : 76.0;
        final play = wide ? 104.0 : 44.0;
        final from = 17 + step * 4 + 14;
        return _CardLayout(
          height: height,
          digit: step * 1.6,
          step: step,
          first: Offset(17 + step * .5, height / 2),
          title: (
            at: Offset(from, height / 2),
            size: width >= 680 ? 17.5 : 16,
            width: width - from - play - 28,
            lines: 2,
          ),
          play: Rect.fromCenter(
            center: Offset(width - play / 2 - 16, height / 2),
            width: play,
            height: 44,
          ),
          playLabel: wide,
        );
      case RewindCardForm.low:
        final wide = width >= 680;
        final play = width >= 900 ? 116.0 : 48.0;
        final from = wide ? 114.0 : 102.0;
        return _CardLayout(
          height: wide ? 112 : 104,
          digit: wide ? 132 : 122,
          step: 0,
          first: wide ? const Offset(60, 56) : const Offset(53, 52),
          title: (
            at: Offset(from, wide ? 41 : 39),
            size: wide ? 23 : 20.5,
            width: width - from - play - 28,
            lines: 1,
          ),
          detail: (
            at: Offset(from, wide ? 70 : 66),
            size: wide ? 15.5 : 14.5,
            width: width - from - play - 28,
            lines: 1,
          ),
          play: Rect.fromCenter(
            center: Offset(width - play / 2 - 16, wide ? 56 : 52),
            width: play,
            height: 48,
          ),
          playLabel: width >= 900,
        );
      case RewindCardForm.tile:
        throw StateError('A tile is set by the strip it is in');
    }
  }

  /// A tile [width] wide in a strip [strip] wide.
  factory _CardLayout.tile(double strip, double width, int digits) {
    if (strip >= 900) {
      return _CardLayout(
        height: 124,
        digit: 118,
        step: 73,
        first: const Offset(56, 62),
        title: (
          at: Offset(104 + (digits - 1) * 73, 62),
          size: 19,
          width: width - 112 - (digits - 1) * 73,
          lines: 2,
        ),
        play: digits > 1
            ? Rect.fromCenter(
                center: Offset(width - 42, 62),
                width: 44,
                height: 44,
              )
            : null,
        playOnHover: true,
      );
    }
    final tablet = strip >= 560;
    final height = tablet ? 150.0 : 118.0;
    final digit = digits > 1
        ? math.min(tablet ? 102.0 : 51.0, (width - 12) / (digits * .62))
        : math.min(tablet ? 122.0 : 86.0, width * 1.14);
    final step = digit * .618;
    return _CardLayout(
      height: height,
      digit: digit,
      step: step,
      first: Offset(width / 2 - (digits - 1) * step / 2, tablet ? 60 : 47),
      title: (
        at: Offset(width / 2, tablet ? 123 : 94),
        size: tablet ? 15.5 : 14,
        width: width - 8,
        lines: 1,
      ),
      centered: true,
    );
  }

  final double height;
  final double digit;
  final double step;

  /// The middle of the first digit.
  final Offset first;
  final _Line title;
  final _Line? detail;
  final Rect? play;
  final bool playLabel;
  final bool centered;
  final bool playOnHover;

  /// The height of a line of words, in letter sizes.
  static const leading = 1.16;

  /// The middles of a title and a detail of these heights. They stand where
  /// the layout has them, or further apart once one takes a second line.
  ({double title, double detail}) apart(double title, double detail) {
    final upper = this.title;
    final lower = this.detail!;
    final one = upper.size * leading;
    final under = lower.size * leading;
    final gap = lower.at.dy - upper.at.dy - (one + under) / 2;
    if (title <= one + 1 && detail <= under + 1) {
      return (title: upper.at.dy, detail: lower.at.dy);
    }
    final between = math.min(gap, math.max(2.0, height - 24 - title - detail));
    final middle = (upper.at.dy - one / 2 + lower.at.dy + under / 2) / 2;
    final top = middle - (title + between + detail) / 2;
    return (title: top + title / 2, detail: top + title + between + detail / 2);
  }

  static _CardLayout lerp(_CardLayout a, _CardLayout b, double t) => t <= 0
      ? a
      : t >= 1
      ? b
      : _CardLayout(
          height: mix(a.height, b.height, t),
          digit: mix(a.digit, b.digit, t),
          step: mix(a.step, b.step, t),
          first: Offset.lerp(a.first, b.first, t)!,
          title: t < .5 ? a.title : b.title,
          detail: t < .5 ? a.detail : b.detail,
          play: Rect.lerp(a.play, b.play, t),
          playLabel: a.playLabel,
        );
}

/// A Rewind to open: its number, made of the covers of its songs, on its own
/// colour. The number goes with the story that opens out of the card.
class RewindCard extends ConsumerStatefulWidget {
  const RewindCard({
    super.key,
    required this.period,
    required this.form,
    required this.corners,
    this.strip,
    this.late = 0,
  });

  final ListeningRewindPeriod period;
  final RewindCardForm form;
  final BorderRadius corners;

  /// The width of the strip a tile is in.
  final double? strip;

  /// Seconds its covers turn after those of the first card.
  final double late;

  @override
  ConsumerState<RewindCard> createState() => _RewindCardState();
}

class _RewindCardState extends ConsumerState<RewindCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _restBetweenTurns = Duration(milliseconds: 4200);

  final _stage = RewindStage(RewindCovers());
  late final Ticker _ticker = createTicker(_tick);
  late final _fold = StageSpring(
    widget.form == RewindCardForm.slim ? 1 : 0,
    stiffness: 170,
    damping: .86,
  );
  final _hover = StageSpring(0, stiffness: 320, damping: .8);

  late RewindNumber _number = _make(const []);
  List<String>? _covers;
  Timer? _turns;
  bool _visible = true;
  bool _automatic = false;
  Duration? _last;
  double _turning = double.infinity;
  int _turned = 0;

  /// The story has the number while it is open.
  bool _lent = false;
  int _pointed = -1;
  late _CardLayout _layout;

  RewindLook get _look => RewindLook.of(widget.period);
  bool get _folds =>
      widget.form == RewindCardForm.big || widget.form == RewindCardForm.slim;

  RewindNumber _make(List<String> covers) =>
      RewindNumber(RewindLook.digitsOf(widget.period, DateTime.now()), covers);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context).textTheme;
    _stage
      ..still = MediaQuery.disableAnimationsOf(context)
      ..mornye = context.isMornye
      ..rtl = Directionality.of(context) == TextDirection.rtl
      ..textScale = (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(
        .9,
        1.2,
      )
      ..setFonts(theme.displayLarge!, theme.bodyLarge!);
    final before = _automatic;
    _automatic =
        TickerMode.valuesOf(context).enabled &&
        (_stage.mornye ||
            MaterialMotionScope.of(
              context,
              MotionArea.pictures,
            ).atLeast(MaterialMotionTier.mid));
    if (_stage.still || before && !_automatic) _settle();
    _scheduleTurns();
  }

  @override
  void didUpdateWidget(RewindCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.period != widget.period) _covers = null;
    if (oldWidget.late != widget.late) _scheduleTurns();
    if (oldWidget.form == widget.form) return;
    _fold.target = widget.form == RewindCardForm.slim ? 1 : 0;
    _move();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _scheduleTurns();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _turns?.cancel();
    _ticker.dispose();
    _stage.dispose();
    _stage.covers.dispose();
    super.dispose();
  }

  /// The covers turn every few seconds while the card can be seen.
  void _scheduleTurns({bool stagger = true}) {
    _turns?.cancel();
    _turns = null;
    if (_stage.still ||
        _lent ||
        !_visible ||
        !_automatic ||
        !WidgetsBinding.instance.framesEnabled ||
        !_number.digits.any((digit) => digit.covers.length > 1)) {
      return;
    }
    // Start each card a little later without ticking through its wait.
    final delay = stagger
        ? Duration(milliseconds: (widget.late * 1000).round())
        : Duration.zero;
    _turns = Timer(_restBetweenTurns + delay, () {
      _turning = 0;
      _turned = 0;
      _move();
      _scheduleTurns(stagger: false);
    });
  }

  void _inView(bool visible) {
    _visible = visible;
    if (!visible && _ticker.isActive) {
      _settle();
      _stage.repaint();
    }
    _scheduleTurns();
  }

  void _settle() {
    _turned = _number.digits.length;
    if (!_lent) _number.step(double.infinity);
    _hover.jump(_hover.target);
    // Keep the height changing with the page unless motion is reduced.
    if (_stage.still) _fold.jump(_fold.target);
    if (_fold.isResting) _ticker.stop();
  }

  void _move() {
    if (_stage.still || !_visible && _fold.isResting) {
      _settle();
      if (_stage.still) setState(() {});
      _stage.repaint();
    } else if (!_ticker.isActive) {
      _last = null;
      _ticker.start();
    }
  }

  void _roll(RewindDigit digit) {
    digit.rollIfReady(_stage.covers, cardSize: _layout.digit * digit.growth);
  }

  void _tick(Duration elapsed) {
    final step = _last == null
        ? 1 / 60
        : math.min((elapsed - _last!).inMicroseconds / 1e6, .05);
    _last = elapsed;
    final digits = _number.digits;
    if (_lent) _turned = digits.length;
    if (_turned < digits.length) {
      _turning += step;
      while (_turned < digits.length && _turning >= _turned * .13) {
        // A digit under the pointer turns by itself.
        if (_pointed < 0) _roll(digits[_turned]);
        _turned++;
      }
    }
    // The digits start one after another and some have only one cover.
    if ((_lent || _number.isResting) && _hover.isResting && _fold.isResting) {
      if (_turned >= digits.length) _ticker.stop();
      return;
    }
    if (!_lent) _number.step(step);
    _hover.step(step);
    if (!_fold.isResting) {
      setState(() => _fold.step(step));
    }
    _stage.repaint();
    if (_turned >= digits.length &&
        (_lent || _number.isResting) &&
        _hover.isResting &&
        _fold.isResting) {
      _ticker.stop();
    }
  }

  /// The digit under the pointer grows and shows its next cover, and the
  /// others make room for it.
  void _point(Offset at, double width) {
    if (_lent) return;
    final digits = _number.digits;
    var near = -1;
    for (final (i, digit) in digits.indexed) {
      final away = at.dx - _placeOf(i, width).dx;
      digit.growth =
          1 +
          (digits.length > 1 ? .2 : .1) *
              math.exp(-math.pow(away / (_layout.digit * .55), 2).toDouble());
      if (away.abs() < _layout.digit * .32) near = i;
    }
    if (near >= 0 && near != _pointed) _roll(digits[near]);
    _pointed = near;
    _hover.target = 1;
    _move();
  }

  void _leave() {
    _pointed = -1;
    if (!_lent) {
      for (final digit in _number.digits) {
        digit.growth = 1;
      }
    }
    _hover.target = 0;
    _move();
  }

  Offset _placeOf(int i, double width) {
    final count = _number.digits.length;
    final step = _layout.step;
    return Offset(
      _stage.rtl && !_layout.centered
          ? width - _layout.first.dx - (count - 1 - i) * step
          : _layout.first.dx + i * step,
      _layout.first.dy,
    );
  }

  Future<void> _open() async {
    if (_lent) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final box = context.findRenderObject()! as RenderBox;
    final toWindow = box.getTransformTo(
      navigator.overlay!.context.findRenderObject(),
    );
    final card = MatrixUtils.transformRect(toWindow, Offset.zero & box.size);
    final scale = card.width / box.size.width;
    final origin = RewindOrigin(
      card: card,
      corners: widget.corners.resolve(Directionality.of(context)),
      digits: [
        for (var i = 0; i < _number.digits.length; i++)
          (
            at: MatrixUtils.transformPoint(
              toWindow,
              _placeOf(i, box.size.width),
            ),
            size: _layout.digit * scale,
          ),
      ],
      number: _number,
    );
    _lent = true;
    _scheduleTurns();
    final watched = ref.read(listeningRewindWatchedProvider.notifier);
    await openListeningRewind(context, widget.period, origin: origin);
    if (widget.period == ListeningRewindPeriod.year) {
      unawaited(watched.mark(DateTime.now().year));
    }
    if (!mounted) return;
    _lent = false;
    _leave();
    _scheduleTurns();
  }

  static final _triangle = Path()
    ..moveTo(-.34, -.46)
    ..lineTo(.46, 0)
    ..lineTo(-.34, .46)
    ..close();

  void _paint(Canvas canvas, Size size) {
    final brush = RewindBrush(canvas, _stage..size = size);
    final l10n = context.l10n;
    final mornye = _stage.mornye;
    final ink = mornye ? const Color(0xFFFFFFFF) : _look.ink;
    final layout = _layout;
    final digits = _number.digits;
    canvas.save();
    if (mornye) {
      canvas.clipRRect(widget.corners.toRRect(Offset.zero & size));
      brush.backdrop(_covers?.firstOrNull, RewindLook.dark);
    }
    final empty = Color.lerp(
      mornye ? RewindLook.dark : _look.color,
      mornye ? _look.color : ink,
      mornye ? .75 : .28,
    )!;
    for (final (i, digit) in digits.indexed) {
      var at = _placeOf(i, size.width);
      for (final (j, other) in digits.indexed) {
        at += Offset((other.growth - 1) * layout.step * .5 * (i - j).sign, 0);
      }
      digit.paint(
        brush,
        at,
        layout.digit * digit.growth,
        page: _look.color,
        empty: empty,
      );
    }

    TextPainter set(_Line line, String text, FontWeight weight) {
      final wanted = line.size * _stage.textScale;
      final size_ = _stage.fit(
        text,
        size: wanted,
        least: math.min(wanted, line.size * .7),
        width: line.width,
        lines: line.lines,
        weight: weight,
      );
      return _stage.text(
        text,
        size: size_,
        color: ink,
        weight: weight,
        tracking: -.02,
        height: _CardLayout.leading,
        maxWidth: line.width,
        maxLines: line.lines,
      );
    }

    void draw(_Line line, TextPainter painter, double middle, double opacity) {
      if (opacity <= .01) return;
      final x = layout.centered
          ? line.at.dx - painter.width / 2
          : _stage.rtl
          ? size.width - line.at.dx - painter.width
          : line.at.dx;
      final from = Offset(x, middle - painter.height / 2);
      if (opacity < 1) {
        canvas.saveLayer(
          from & painter.size,
          Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
        );
      }
      painter.paint(canvas, from);
      if (opacity < 1) canvas.restore();
    }

    final fold = _folds ? _fold.value.clamp(0.0, 1.0) : 0.0;
    if (fold < .5) {
      final title = set(layout.title, _title(l10n), FontWeight.w700);
      var middle = layout.title.at.dy;
      if (layout.detail case final line?) {
        final detail = set(line, _detail(l10n), FontWeight.w500);
        final places = layout.apart(title.height, detail.height);
        middle = places.title;
        draw(line, detail, places.detail, 1 - fold * 3);
      }
      draw(layout.title, title, middle, 1 - fold * 2.4);
    } else {
      draw(
        layout.title,
        set(layout.title, l10n.listeningRewindAgain, FontWeight.w700),
        layout.title.at.dy,
        fold * 2.4 - 1.4,
      );
    }

    if (layout.play case final play?) {
      final hover = _hover.value;
      final grown = layout.playOnHover ? hover : 1 + hover * .045;
      if (grown > .01) {
        final at = Offset(
          _stage.rtl ? size.width - play.center.dx : play.center.dx,
          play.center.dy,
        );
        canvas
          ..save()
          ..translate(at.dx, at.dy)
          ..scale(grown);
        final body = Rect.fromCenter(
          center: Offset.zero,
          width: play.width,
          height: play.height,
        );
        final on = mornye ? const Color(0xFFFFFFFF) : _look.color;
        brush.box(
          body,
          play.height / 2,
          mornye ? const Color(0x33FFFFFF) : ink,
        );
        final label = layout.playLabel && play.width > play.height * 1.6
            ? _stage.text(
                l10n.tooltipPlay,
                size: 17,
                color: on,
                weight: FontWeight.w700,
                tracking: -.01,
                maxWidth: play.width - 54,
              )
            : null;
        final glyph = play.height * .3;
        final side = label == null ? 0.0 : (label.width + 8) / 2;
        canvas
          ..save()
          ..translate(_stage.rtl ? side : -side, 0)
          // Play points the way a song runs, in every language.
          ..scale(glyph)
          ..drawPath(
            _triangle,
            Paint()
              ..color = on
              ..style = PaintingStyle.fill,
          )
          ..drawPath(
            _triangle,
            Paint()
              ..color = on
              ..style = PaintingStyle.stroke
              ..strokeWidth = .22
              ..strokeJoin = StrokeJoin.round,
          )
          ..restore();
        label?.paint(
          canvas,
          Offset(
            _stage.rtl
                ? side - glyph / 2 - 8 - label.width
                : glyph / 2 + 8 - side,
            -label.height / 2,
          ),
        );
        canvas.restore();
      }
    }
    canvas.restore();
  }

  String _title(AppLocalizations l10n) => switch (widget.form) {
    RewindCardForm.big || RewindCardForm.slim => l10n.listeningRewindYearReady,
    RewindCardForm.low when widget.period == ListeningRewindPeriod.weeks =>
      l10n.listeningRewindWeeksOfMusic,
    _ => periodWord(l10n, widget.period),
  };

  String _detail(AppLocalizations l10n) =>
      _folds ? l10n.listeningRewindYearBanner : l10n.listeningRewindReady;

  String _spoken(AppLocalizations l10n) => switch (widget.form) {
    RewindCardForm.big =>
      '${l10n.listeningRewindYearReady}. ${l10n.listeningRewindYearBanner}',
    RewindCardForm.slim =>
      '${l10n.listeningRewindYearTitle('${DateTime.now().year}')}. '
          '${l10n.listeningRewindAgain}',
    RewindCardForm.low || RewindCardForm.tile =>
      '${l10n.listeningRewind}, '
          '${listeningRewindPeriodLabel(context, widget.period)}',
  };

  @override
  Widget build(BuildContext context) {
    final covers = ref
        .watch(listeningRewindCoversProvider(widget.period))
        .value;
    if (covers != null && covers != _covers && !_lent) {
      _covers = covers;
      _number = _make(covers);
      _turned = _number.digits.length;
      _scheduleTurns();
    }
    final mornye = context.isMornye;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final count = _number.digits.length;
        _layout = switch (widget.form) {
          RewindCardForm.tile => _CardLayout.tile(widget.strip!, width, count),
          RewindCardForm.low => _CardLayout.of(widget.form, width, count),
          _ => _CardLayout.lerp(
            _CardLayout.of(RewindCardForm.big, width, count),
            _CardLayout.of(RewindCardForm.slim, width, count),
            _fold.value,
          ),
        };
        return Semantics(
          button: true,
          label: _spoken(context.l10n),
          onTap: _open,
          excludeSemantics: true,
          child: MouseRegion(
            onHover: (event) => _point(event.localPosition, width),
            onExit: (_) => _leave(),
            child: Listener(
              onPointerDown: (event) => _point(event.localPosition, width),
              onPointerUp: (event) => _leave(),
              onPointerCancel: (event) => _leave(),
              child: ExpressivePressable(
                onTap: _open,
                color: mornye ? RewindLook.dark : _look.color,
                shape: RoundedRectangleBorder(borderRadius: widget.corners),
                child: OnScreenListener(
                  onChanged: _inView,
                  child: CustomPaint(
                    painter: RewindPainter(_stage, _paint),
                    size: Size(width, _layout.height),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The Library's seasonal Rewind card. It shows only while
/// [listeningRewindSpotlightProvider] has a Rewind to offer and opens that
/// period directly.
class ListeningRewindBanner extends ConsumerWidget {
  const ListeningRewindBanner({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spotlight = ref.watch(listeningRewindSpotlightProvider).value;
    final watched = ref.watch(listeningRewindWatchedProvider);
    final yearly = spotlight == ListeningRewindSpotlight.yearly;
    // Which card the year gets is known before one shows.
    final shown = spotlight != null && (!yearly || !watched.isLoading);
    final corners = BorderRadius.circular(
      context.isMornye
          ? 22
          : yearly
          ? 30
          : 28,
    );
    final Widget card = shown
        ? Padding(
            padding: margin ?? EdgeInsets.zero,
            child: RewindCard(
              key: ValueKey(spotlight),
              period: spotlight.period,
              form: !yearly
                  ? RewindCardForm.low
                  : watched.value == DateTime.now().year
                  ? RewindCardForm.slim
                  : RewindCardForm.big,
              corners: corners,
            ),
          )
        : const SizedBox(width: double.infinity);
    // Growing this banner lays out the rest of the Library on every tick.
    if (!context.isMornye &&
        MaterialMotionScope.of(context, MotionArea.pictures) ==
            MaterialMotionTier.low) {
      return card;
    }
    // Grows in on the default spatial spring rather than shifting the list
    // when the check completes. Reduced motion shows it at once: a size
    // animation of no length would finish inside its own layout.
    final grow = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
      mornye: MornyeMotion.standard,
    );
    if (grow.duration == Duration.zero) return card;
    return _GrowIn(shown: shown, motion: grow, child: card);
  }
}

/// Opens the room for [child] when it comes and closes it when it goes. A
/// card that folds sets its own height in between.
class _GrowIn extends StatelessWidget {
  const _GrowIn({
    required this.shown,
    required this.motion,
    required this.child,
  });

  final bool shown;
  final AppMotionSpec motion;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(end: shown ? 1 : 0),
    duration: motion.duration,
    curve: motion.curve,
    builder: (context, open, child) => ClipRect(
      clipBehavior: open >= 1 ? Clip.none : Clip.hardEdge,
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: math.max(0, open),
        child: child,
      ),
    ),
    child: child,
  );
}

/// Every period with a story side by side, under [heading]: the way into
/// Rewind from the listening statistics. Nothing shows without one.
class ListeningRewindStrip extends ConsumerWidget {
  const ListeningRewindStrip({super.key, this.heading, this.margin});

  final Widget? heading;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final periods = ref.watch(listeningRewindPeriodsProvider).value ?? const [];
    // The stories are looked for once the page is open, so the strip makes
    // its room with motion.
    return SettingsRevealSlot(
      child: periods.isEmpty ? null : _cards(context, periods),
    );
  }

  Widget _cards(BuildContext context, List<ListeningRewindPeriod> periods) {
    final mornye = context.isMornye;
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?heading,
          if (periods.length == 1)
            RewindCard(
              period: periods.single,
              form: periods.single == ListeningRewindPeriod.year
                  ? RewindCardForm.slim
                  : RewindCardForm.low,
              corners: BorderRadius.circular(mornye ? 18 : 28),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final gap = width >= 900
                    ? 10.0
                    : width >= 560
                    ? 8.0
                    : 6.0;
                final others = periods.length - 1;
                final room = width - gap * others;
                // The year has four digits, so it takes what is left.
                final year = periods.last == ListeningRewindPeriod.year;
                final (most, least) = width >= 900
                    ? (206.0, 420.0)
                    : width >= 560
                    ? (156.0, 270.0)
                    : (76.0, 132.0);
                final small = year
                    ? math.min(most, (room - least) / others)
                    : room / periods.length;
                const outer = Radius.circular(28);
                const inner = Radius.circular(9);
                return Row(
                  children: [
                    for (final (i, period) in periods.indexed) ...[
                      if (i > 0) SizedBox(width: gap),
                      SizedBox(
                        width: year && i == others
                            ? room - small * others
                            : small,
                        child: RewindCard(
                          key: ValueKey(period),
                          period: period,
                          form: RewindCardForm.tile,
                          strip: width,
                          late: i * .16,
                          corners: mornye
                              ? BorderRadius.circular(18)
                              : BorderRadiusDirectional.horizontal(
                                  start: i == 0 ? outer : inner,
                                  end: i == others ? outer : inner,
                                ).resolve(Directionality.of(context)),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
