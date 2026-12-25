import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// Tells the shell the background of a page that has its own colour, as a
/// page tinted by its cover, so the floating chrome fades into that colour.
class PageGround extends StatefulWidget {
  const PageGround({
    super.key,
    required this.color,
    required this.container,
    required this.child,
  });

  final Color color;

  /// The tone of a panel beside the page, as a tablet's rail.
  final Color container;
  final Widget child;

  static final _pages = <_PageGroundState>[];

  /// The colours of the page in view, null for the app's own.
  static final ValueNotifier<({Color color, Color container})?> shown =
      ValueNotifier(null);

  static bool _scheduled = false;

  static void _update() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _scheduled = false;
        PageGround? top;
        for (final page in _pages) {
          if (page._inView) top = page.widget;
        }
        shown.value = top == null
            ? null
            : (color: top.color, container: top.container);
      })
      ..ensureVisualUpdate();
  }

  @override
  State<PageGround> createState() => _PageGroundState();
}

/// Builds with the background of the page in view, moving from one page's to
/// the next. Under the full player it keeps the one it had.
class PageGroundBuilder extends StatefulWidget {
  const PageGroundBuilder({
    super.key,
    required this.surface,
    this.container = false,
    required this.builder,
    this.child,
  });

  /// The colour beside a page without one of its own.
  final Color surface;

  /// Takes the page's panel tone instead of its background.
  final bool container;
  final ValueWidgetBuilder<Color> builder;
  final Widget? child;

  @override
  State<PageGroundBuilder> createState() => _PageGroundBuilderState();
}

class _PageGroundBuilderState extends State<PageGroundBuilder> {
  static const _fade = AppMotionSpec(
    Duration(milliseconds: 250),
    Curves.easeOut,
  );

  Color? _ground;

  @override
  Widget build(BuildContext context) {
    final covered = !TickerMode.valuesOf(context).enabled;
    return ValueListenableBuilder(
      valueListenable: PageGround.shown,
      child: widget.child,
      builder: (context, ground, child) {
        if (!covered) {
          _ground = widget.container ? ground?.container : ground?.color;
        }
        final motion = AppMotion.effects(context, _fade);
        return TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: _ground ?? widget.surface),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, color, child) =>
              widget.builder(context, color ?? widget.surface, child),
          child: child,
        );
      },
    );
  }
}

class _PageGroundState extends State<PageGround> {
  ModalRoute<Object?>? _route;

  /// Whether the page shows or is on its way in, rather than out.
  bool get _inView {
    if (!mounted || !TickerMode.getValuesNotifier(context).value.enabled) {
      return false;
    }
    final own = _route?.animation?.status;
    final above = _route?.secondaryAnimation?.status;
    return own != AnimationStatus.reverse &&
        own != AnimationStatus.dismissed &&
        above != AnimationStatus.forward &&
        above != AnimationStatus.completed;
  }

  @override
  void initState() {
    super.initState();
    PageGround._pages.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    TickerMode.valuesOf(context);
    final route = ModalRoute.of(context);
    if (route != _route) {
      _follow(false);
      _route = route;
      _follow(true);
    }
    PageGround._update();
  }

  void _follow(bool follow) {
    for (final animation in [_route?.animation, _route?.secondaryAnimation]) {
      follow
          ? animation?.addStatusListener(_onStatus)
          : animation?.removeStatusListener(_onStatus);
    }
  }

  void _onStatus(AnimationStatus _) => PageGround._update();

  @override
  void didUpdateWidget(PageGround oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.color != widget.color ||
        oldWidget.container != widget.container) {
      PageGround._update();
    }
  }

  @override
  void dispose() {
    _follow(false);
    PageGround._pages.remove(this);
    PageGround._update();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
