import 'package:material_ui/material_ui.dart';

/// The cover's accents on a song menu while they move to a new cover's.
class MenuAccents extends InheritedWidget {
  const MenuAccents({
    super.key,
    required this.app,
    required this.live,
    required super.child,
  });

  /// The app's own theme, whose surfaces and words the menu keeps.
  final ThemeData app;

  /// [app] with the accents as they are in this frame.
  final ThemeData live;

  static MenuAccents? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MenuAccents>();

  @override
  bool updateShouldNotify(MenuAccents oldWidget) =>
      app != oldWidget.app || live != oldWidget.live;
}

/// A page whose rows show the accents only in their ink: it takes them in one
/// step, once they and the sheet have come to rest, instead of being built
/// again on every frame. What shows an accent at rest is in [LiveAccents].
class HeldAccents extends StatefulWidget {
  const HeldAccents({super.key, required this.child});

  final Widget child;

  @override
  State<HeldAccents> createState() => _HeldAccentsState();
}

class _HeldAccentsState extends State<HeldAccents> {
  late ThemeData _app;
  late ThemeData _live;
  ThemeData? _held;
  bool _waiting = false;
  Animation<double>? _sheet;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final accents = MenuAccents.maybeOf(context);
    final live = accents?.live ?? Theme.of(context);
    final app = accents?.app ?? live;
    // Another app theme changes the surfaces too, so it shows at once.
    if (_held == null || !identical(app, _app) && app != _app) _held = live;
    _app = app;
    _live = live;
    _sheet = ModalRoute.of(context)?.animation;
    if (!identical(_held, live)) _wait();
  }

  void _wait() {
    if (_waiting) return;
    _waiting = true;
    final before = _live;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        WidgetsBinding.instance
          ..addPostFrameCallback((_) {
            _waiting = false;
            if (!mounted || identical(_held, _live)) return;
            if (!identical(before, _live) || (_sheet?.isAnimating ?? false)) {
              return _wait();
            }
            setState(() => _held = _live);
          })
          ..scheduleFrame();
      })
      ..scheduleFrame();
  }

  @override
  Widget build(BuildContext context) =>
      Theme(data: _held!, child: widget.child);
}

/// Follows the accents on every frame inside a [HeldAccents] page while
/// [active].
class LiveAccents extends StatelessWidget {
  const LiveAccents({super.key, this.active = true, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data:
        (active ? MenuAccents.maybeOf(context)?.live : null) ??
        Theme.of(context),
    child: child,
  );
}
