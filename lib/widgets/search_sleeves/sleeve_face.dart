import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_button.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_stack.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_tone.dart';

/// One sleeve: the cover, under a tone of its own colour that carries the
/// words. Closed, it shows its name on its leading edge; open, the tone draws
/// aside and the cover shows whole.
class SleeveFace extends StatelessWidget {
  const SleeveFace({
    super.key,
    required this.view,
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.onTap,
    this.colorSource,
    this.second = false,
    this.compact = false,
    this.fallbackIcon = Icons.music_note,
    this.semanticLabel,
    this.semanticAction,
    this.onMenu,
    this.closedEnd,
    this.openCorner,
    this.openTitle,
    this.openDetail,
    this.openFoot,
    this.band,
  });

  final SleeveView view;
  final String title;
  final String subtitle;

  /// The artwork, or null to show only the tone.
  final String? cover;

  /// Where the tone comes from, when that is not [cover].
  final String? colorSource;

  /// Every second sleeve is a step lighter.
  final bool second;

  /// A narrower sleeve that shows its title alone.
  final bool compact;
  final IconData fallbackIcon;

  /// Null on an open sleeve that has nothing more to open.
  final VoidCallback? onTap;
  final String? semanticLabel;
  final String? semanticAction;

  /// The sleeve's menu, for a screen reader's long press.
  final VoidCallback? onMenu;

  /// The button of a closed sleeve.
  final Widget Function(BuildContext context, SleeveTone tone)? closedEnd;

  /// What takes its place on an open one.
  final Widget Function(BuildContext context, SleeveTone tone)? openCorner;

  /// The words of an open sleeve, each its plain text when null.
  final Widget Function(BuildContext context, TextStyle style)? openTitle;
  final Widget Function(BuildContext context, TextStyle style)? openDetail;

  /// The buttons of an open sleeve.
  final Widget Function(BuildContext context, SleeveTone tone)? openFoot;

  /// Lies over a closed sleeve, such as how much of a song has come in.
  final Widget Function(BuildContext context, SleeveTone tone)? band;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CoverSourceColorBuilder(
      imageSource: colorSource ?? cover,
      builder: (context, source) => TweenAnimationBuilder<SleeveTone>(
        tween: SleeveToneTween(
          end: SleeveTone.of(scheme, source, second: second),
        ),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : MotionPace.duration(const Duration(milliseconds: 220)),
        builder: (context, tone, _) => _Face(face: this, tone: tone),
      ),
    );
  }
}

class _Face extends StatefulWidget {
  const _Face({required this.face, required this.tone});

  final SleeveFace face;
  final SleeveTone tone;

  @override
  State<_Face> createState() => _FaceState();
}

class _FaceState extends State<_Face> {
  late SleevePose _pose;

  /// Whether it shows any of what only an open sleeve has.
  late bool _opened;
  ValueNotifier<bool>? _hover;
  ValueNotifier<bool> get _hovered => _hover ??= ValueNotifier(false);

  bool get _open => _pose.open.target > 0 || _pose.open.value > .02;

  @override
  void initState() {
    super.initState();
    _pose = widget.face.view.pose..addListener(_moved);
    _opened = _open;
  }

  @override
  void didUpdateWidget(_Face oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pose = widget.face.view.pose;
    if (pose != _pose) {
      _pose.removeListener(_moved);
      _pose = pose..addListener(_moved);
    }
    _opened = _open;
  }

  @override
  void dispose() {
    _pose.removeListener(_moved);
    _hover?.dispose();
    super.dispose();
  }

  void _moved() {
    if (_opened != _open) setState(() => _opened = _open);
  }

  @override
  Widget build(BuildContext context) {
    final face = widget.face;
    final open = _pose.open.target > 0;
    return Semantics(
      container: true,
      button: face.onTap != null,
      selected: open,
      label:
          face.semanticLabel ??
          [
            face.title,
            face.subtitle,
          ].where((part) => part.isNotEmpty).join(', '),
      onTapHint: face.semanticAction,
      onLongPress: face.onMenu,
      child: ColoredBox(
        color: widget.tone.fill,
        child: LayoutBuilder(
          builder: (context, box) => face.view.axis == Axis.vertical
              ? _down(context, box.biggest)
              : _across(context, box.biggest),
        ),
      ),
    );
  }

  /// Rebuilds [child]'s wrapper as the sleeve opens and closes.
  Widget _with(
    Widget Function(double open, Widget? child) builder, [
    Widget? child,
  ]) => AnimatedBuilder(
    animation: _pose,
    builder: (_, child) => builder(widget.face.view.open, child),
    child: child,
  );

  Widget _fade(double Function(double open) at, Widget child) =>
      _with((open, child) {
        final shown = at(open).clamp(0.0, 1.0);
        return Visibility(
          visible: shown > 0,
          maintainState: true,
          child: Opacity(opacity: shown, child: child),
        );
      }, child);

  Widget _image(double side) {
    final face = widget.face;
    final tone = widget.tone;
    final url = face.cover ?? '';
    Widget blank(BuildContext _) => ColoredBox(
      color: tone.fill,
      child: Center(
        child: Icon(
          face.fallbackIcon,
          size: math.min(140, side * .4),
          color: tone.quiet,
        ),
      ),
    );
    if (url.isEmpty) return blank(context);
    final pixels = (side * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(1, 720);
    return ExcludeSemantics(
      child: LocalOrNetworkCoverImage(
        url: url,
        width: side,
        height: side,
        localCacheWidth: pixels,
        networkCacheWidth: pixels,
        placeholder: blank,
      ),
    );
  }

  Widget get _press => Builder(
    // Leaving Search cancels the tap without rebuilding the whole sleeve.
    builder: (context) {
      final tap = TickerMode.valuesOf(context).enabled
          ? widget.face.onTap
          : null;
      return Semantics(
        onTap: tap,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: tap,
            canRequestFocus: false,
            excludeFromSemantics: true,
            hoverColor: Colors.transparent,
            splashColor: widget.tone.ink.withValues(alpha: .1),
            highlightColor: widget.tone.ink.withValues(alpha: .06),
            onHover: widget.face.view.axis == Axis.horizontal
                ? (hovered) => _hovered.value = hovered
                : null,
          ),
        ),
      );
    },
  );

  TextStyle _titleStyle(BuildContext context, double size) =>
      Theme.of(context).textTheme.titleLarge!.copyWith(
        fontSize: size,
        height: 1.22,
        fontWeight: FontWeight.w700,
        letterSpacing: -.012 * size,
        color: widget.tone.ink,
      );

  TextStyle _detailStyle(BuildContext context, double size) =>
      Theme.of(context).textTheme.bodyMedium!.copyWith(
        fontSize: size,
        height: 1.3,
        fontWeight: FontWeight.w500,
        color: widget.tone.ink.withValues(alpha: .86),
      );

  Widget _words(
    BuildContext context, {
    required TextStyle title,
    required TextStyle? detail,
  }) => ExcludeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.face.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: title,
        ),
        if (detail != null && widget.face.subtitle.isNotEmpty)
          Text(
            widget.face.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: detail,
          ),
      ],
    ),
  );

  Widget _openWords(BuildContext context) {
    final face = widget.face;
    final title = _titleStyle(context, 28);
    final detail = _detailStyle(context, 15.5);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        face.openTitle?.call(context, title) ??
            Text(
              face.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: title,
            ),
        const SizedBox(height: 2),
        face.openDetail?.call(context, detail) ??
            Text(
              face.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: detail,
            ),
      ],
    );
  }

  /// The tone over the head of an open cover, where the words are.
  Widget _shade(double height) => _fade(
    (open) => open,
    IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                widget.tone.fill,
                widget.tone.fill.withValues(alpha: .74),
                widget.tone.fill.withValues(alpha: 0),
              ],
              stops: const [.14, .5, 1],
            ),
          ),
        ),
      ),
    ),
  );

  /// The sleeves lie on each other, one above the next.
  Widget _down(BuildContext context, Size size) {
    final face = widget.face;
    final tone = widget.tone;
    final view = face.view;
    final ltr = Directionality.of(context) == TextDirection.ltr;
    // Wide and short, as a phone on its side: the cover keeps to the end.
    final side = math.min(size.width, 560.0);
    final aside = size.width > side + 1;
    final compact = face.compact;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        PositionedDirectional(
          end: 0,
          top: 0,
          width: side,
          height: side,
          child: _image(side),
        ),
        // The tone draws aside as the sleeve opens. Beside a cover that does
        // not reach across it stays, and only frees the cover.
        PositionedDirectional(
          end: aside ? side - 1 : null,
          start: 0,
          top: 0,
          bottom: 0,
          width: aside ? null : size.width,
          child: aside
              ? ColoredBox(color: tone.fill)
              : _with(
                  (open, child) => FractionalTranslation(
                    translation: Offset((ltr ? -1.24 : 1.24) * open, 0),
                    child: child,
                  ),
                  _veil(compact),
                ),
        ),
        if (aside)
          PositionedDirectional(
            end: 0,
            top: 0,
            bottom: 0,
            width: side,
            child: _veil(compact, from: 0, to: .5),
          ),
        if (_opened && !aside)
          Positioned(left: 0, right: 0, top: 0, child: _shade(214)),
        if (face.band != null)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: view.closed + 2,
            child: _fade(
              (open) => 1 - open * 2,
              IgnorePointer(child: face.band!(context, tone)),
            ),
          ),
        Positioned.fill(child: _press),
        PositionedDirectional(
          start: 24,
          end: face.closedEnd == null ? 24 : 78,
          top: 0,
          height: view.closed,
          child: IgnorePointer(
            child: _fade(
              (open) => 1 - open * 2.6,
              _with(
                (open, child) => Transform.scale(
                  scale: 1 + open * .4,
                  alignment: AlignmentDirectional.centerStart.resolve(
                    Directionality.of(context),
                  ),
                  child: child,
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _words(
                    context,
                    title: _titleStyle(context, compact ? 18 : 20),
                    detail: compact ? null : _detailStyle(context, 14),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_opened)
          PositionedDirectional(
            start: 24,
            end: aside ? side * .86 : 72,
            top: 18,
            child: _fade(
              (open) => open * 1.7 - .7,
              _with(
                (open, child) => Transform.scale(
                  scale: .72 + open * .28,
                  alignment: AlignmentDirectional.topStart.resolve(
                    Directionality.of(context),
                  ),
                  child: child,
                ),
                _openWords(context),
              ),
            ),
          ),
        if (face.closedEnd != null)
          PositionedDirectional(
            end: compact ? 6 : 14,
            top: (view.closed - (compact ? 40 : sleeveRoundButton)) / 2,
            child: _shrinking(face.closedEnd!(context, tone)),
          ),
        if (_opened && face.openCorner != null)
          PositionedDirectional(
            end: 12,
            top: 12,
            child: _fade(
              (open) => open * 2 - 1,
              face.openCorner!(context, tone),
            ),
          ),
        if (_opened && face.openFoot != null)
          PositionedDirectional(
            start: 18,
            end: 18,
            top: 0,
            child: _foot(
              context,
              (opened) => opened - sleeveWideButton - (opened > 250 ? 24 : 16),
            ),
          ),
      ],
    );
  }

  Widget _veil(bool compact, {double from = .46, double to = .74}) =>
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd,
            colors: [widget.tone.fill, widget.tone.fill.withValues(alpha: 0)],
            stops: [from, to],
          ),
        ),
      );

  Widget _shrinking(Widget child) => _with((open, child) {
    final shown = (1 - open * 2).clamp(0.0, 1.0);
    return Visibility(
      visible: shown > 0,
      maintainState: true,
      child: IgnorePointer(
        ignoring: open > .5,
        child: Opacity(
          opacity: shown,
          child: Transform.scale(scale: 1 - open * .6, child: child),
        ),
      ),
    );
  }, child);

  Widget _foot(BuildContext context, double Function(double opened) at) =>
      _with((open, child) {
        final shown = (open * 2 - 1).clamp(0.0, 1.0);
        return Transform.translate(
          offset: Offset(0, at(widget.face.view.opened) + (1 - open) * 30),
          child: IgnorePointer(
            ignoring: open < .5,
            child: Opacity(opacity: shown, child: child),
          ),
        );
      }, widget.face.openFoot!(context, widget.tone));

  /// The sleeves stand beside each other, as records on a shelf.
  Widget _across(BuildContext context, Size size) {
    final face = widget.face;
    final tone = widget.tone;
    final view = face.view;
    final compact = face.compact;
    final width = view.opened;
    final side = math.max(size.height, face.openFoot == null ? 0.0 : width);
    final name = _titleStyle(context, compact ? 28 : 23);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        PositionedDirectional(
          start: math.min(0, (width - side) / 2),
          top: (size.height - side) / 2,
          width: side,
          height: side,
          child: _image(side),
        ),
        // It reaches past the sleeve, so its end is clear when it draws away.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: size.height * 1.5,
          child: _with(
            (open, child) => FractionalTranslation(
              translation: Offset(0, -1.04 * open),
              child: child,
            ),
            ValueListenableBuilder(
              valueListenable: _hovered,
              builder: (context, hovered, child) => AnimatedOpacity(
                opacity: hovered && !_opened ? .84 : 1,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : MotionPace.duration(const Duration(milliseconds: 160)),
                child: child,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      tone.fill,
                      tone.fill.withValues(alpha: .5),
                      tone.fill.withValues(alpha: 0),
                    ],
                    stops: const [.56 / 1.5, 1 / 1.5, 1],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_opened) Positioned(left: 0, right: 0, top: 0, child: _shade(230)),
        if (face.band != null)
          // The rest of the full-width face lies behind the next sleeves.
          // Keep the wave and its visibility check on the exposed strip.
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: view.closed + (view.last ? view.end : sleeveCorner),
            child: _fade(
              (open) => 1 - open * 2,
              IgnorePointer(child: face.band!(context, tone)),
            ),
          ),
        Positioned.fill(child: _press),
        PositionedDirectional(
          start: 0,
          top: 24,
          bottom: face.closedEnd == null ? 24 : 84,
          width: view.closed,
          child: IgnorePointer(
            child: _fade(
              (open) => 1 - open * 2.4,
              Center(
                child: RotatedBox(
                  quarterTurns: 1,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _words(
                      context,
                      title: name,
                      detail: compact ? null : _detailStyle(context, 14),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_opened)
          PositionedDirectional(
            start: 28,
            top: 22,
            width: math.max(0, width - 28 - 72),
            child: _fade((open) => open * 2 - 1, _openWords(context)),
          ),
        if (face.closedEnd != null)
          PositionedDirectional(
            start: 0,
            width: view.closed,
            bottom: 18,
            child: Center(child: _shrinking(face.closedEnd!(context, tone))),
          ),
        if (_opened && face.openCorner != null)
          PositionedDirectional(
            start: math.max(0, width - 60),
            top: 12,
            child: _fade(
              (open) => open * 2 - 1,
              face.openCorner!(context, tone),
            ),
          ),
        if (_opened && face.openFoot != null)
          PositionedDirectional(
            start: 24,
            width: math.max(0, width - 48),
            bottom: 24,
            child: _foot(context, (_) => 0),
          ),
      ],
    );
  }
}
