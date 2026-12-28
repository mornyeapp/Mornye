import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/recognition/mornye/identify_form.dart';
import 'package:mornye/screens/recognition/mornye/mornye_identify.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';

/// Whether a panel hangs from the microphone button, which is lit then.
final _panelOpen = ValueNotifier(false);

/// How Identify Song was opened, for the page itself.
class IdentifyScope extends InheritedWidget {
  const IdentifyScope({
    super.key,
    required this.form,
    required this.opener,
    this.top,
    required super.child,
  });

  final IdentifyForm form;

  /// Where the panel starts under its button, null without a button.
  final double? top;

  /// The page under it, which opens what follows once it has closed.
  final BuildContext opener;

  static IdentifyScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IdentifyScope>();

  @override
  bool updateShouldNotify(IdentifyScope oldWidget) =>
      form != oldWidget.form ||
      opener != oldWidget.opener ||
      top != oldWidget.top;
}

/// Where [button] is on the overlay, which the interface size scales too.
Rect? _onOverlay(NavigatorState? navigator, Rect? button) {
  final overlay = navigator?.overlay?.context.findRenderObject();
  return button == null || overlay is! RenderBox
      ? null
      : overlay.globalToLocal(button.topLeft) & button.size;
}

/// Opens [page] over the one that is there: a sheet on a phone, elsewhere a
/// panel at the button [from]. Returns the words to search for, if any.
Future<String?> openIdentify(
  BuildContext context, {
  required Widget page,
  BuildContext? from,
}) async {
  // A shortcut can ask again while it is there.
  if (MornyeIdentify.isOpen) return null;
  final form = IdentifyForm.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  Rect? find() => _onOverlay(
    navigator,
    from != null && from.mounted ? mornyeMenuAnchor(from) : null,
  );
  final button = form.isSheet ? null : find();
  Widget build(BuildContext _) => IdentifyScope(
    form: form,
    opener: context,
    top: button == null ? null : button.bottom + form.under,
    child: page,
  );
  if (form.isSheet) {
    return showAppModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: false,
      builder: build,
    );
  }
  final anchor = button == null ? null : mornyeMenuAnchor(from!);
  _panelOpen.value = anchor != null;
  try {
    if (form == IdentifyForm.computer) {
      return await navigator.push(
        _IdentifyPanelRoute(
          find: find,
          themes: InheritedTheme.capture(from: context, to: navigator.context),
          builder: build,
          barrierLabel: MaterialLocalizations.of(
            context,
          ).modalBarrierDismissLabel,
        ),
      );
    }
    return await showMornyeContextMenu<String>(
      context: context,
      // Below the search field, not only below its button.
      anchor: anchor == null
          ? null
          : anchor.topLeft & Size(anchor.width, anchor.height + 4),
      maxWidth: form.width,
      builder: build,
    );
  } finally {
    _panelOpen.value = false;
  }
}

/// The microphone button of the search field, lit while its panel is open.
class IdentifyButtonLight extends StatelessWidget {
  const IdentifyButtonLight({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!context.isMornye) return child;
    final fill = MornyeTheme.controlFill(context);
    final motion = MornyeMotion.effectsFast;
    return ValueListenableBuilder(
      valueListenable: _panelOpen,
      builder: (context, open, child) => TweenAnimationBuilder<double>(
        tween: Tween(end: open ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, light, child) => DecoratedBox(
          // Without a color it paints nothing at all.
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: light <= 0
                ? null
                : fill.withValues(alpha: fill.a * light.clamp(0, 1)),
          ),
          child: child,
        ),
        child: child,
      ),
      child: child,
    );
  }
}

/// The panel of a computer. It grows out of the button and, as every menu
/// there, only fades as it goes.
class _IdentifyPanelRoute extends PopupRoute<String> {
  _IdentifyPanelRoute({
    required this.find,
    required this.themes,
    required this.builder,
    required this.barrierLabel,
  });

  /// Finds the button on the screen, null when there is none.
  final Rect? Function() find;
  final CapturedThemes themes;
  final WidgetBuilder builder;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => MornyeMotion.standard.duration;

  @override
  Duration get reverseTransitionDuration => MornyeMotion.effectsFast.duration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: _PanelPlace(
      animation: animation,
      find: find,
      child: themes.wrap(Builder(builder: builder)),
    ),
  );
}

class _PanelPlace extends StatefulWidget {
  const _PanelPlace({
    required this.animation,
    required this.find,
    required this.child,
  });

  final Animation<double> animation;
  final Rect? Function() find;
  final Widget child;

  @override
  State<_PanelPlace> createState() => _PanelPlaceState();
}

class _PanelPlaceState extends State<_PanelPlace> {
  late Rect? _button = widget.find();
  Size? _window;
  late final _grow = CurvedAnimation(
    parent: widget.animation,
    curve: MornyeMotion.standard.curve,
    reverseCurve: const Threshold(0),
  );
  late final _fade = CurvedAnimation(
    parent: widget.animation,
    curve: const Interval(0, .4, curve: Curves.easeOut),
    reverseCurve: Curves.easeOutQuad.flipped,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final window = MediaQuery.sizeOf(context);
    if (_window != null && _window != window) {
      // The button has its new place once the page has been laid out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final button = widget.find();
        if (button != null) setState(() => _button = button);
      });
    }
    _window = window;
  }

  @override
  void dispose() {
    _grow.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final from = _button?.bottomCenter;
    final still = MediaQuery.disableAnimationsOf(context);
    return FadeTransition(
      opacity: _fade,
      child: ScaleTransition(
        scale: Tween(begin: still ? 1.0 : .88, end: 1.0).animate(_grow),
        alignment: from == null
            ? Alignment.topCenter
            : FractionalOffset.fromOffsetAndSize(from, window),
        child: CustomSingleChildLayout(
          delegate: _PanelLayout(
            button: _button,
            rtl: Directionality.of(context) == TextDirection.rtl,
            // The app's own window buttons stay above it.
            top: desktopOwnTitleBarFor(context)
                ? desktopTitleBarHeightFor(context)
                : 0,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Hangs the panel from the button, their trailing edges in line.
class _PanelLayout extends SingleChildLayoutDelegate {
  const _PanelLayout({
    required this.button,
    required this.rtl,
    required this.top,
  });

  final Rect? button;
  final bool rtl;
  final double top;

  static final _margin = IdentifyForm.computer.margin;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(
      IdentifyForm.computer.width,
      math.max(0.0, constraints.maxWidth - _margin * 2),
    );
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: math.max(0, constraints.maxHeight - top - _margin * 2),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final right = math.max(_margin, size.width - _margin - childSize.width);
    final highest = top + _margin;
    final lowest = math.max(highest, size.height - _margin - childSize.height);
    final button = this.button;
    final (x, y) = button == null
        ? ((size.width - childSize.width) / 2, size.height * .18)
        : (
            rtl ? button.left - 4 : button.right + 4 - childSize.width,
            button.bottom + IdentifyForm.computer.under,
          );
    return Offset(x.clamp(_margin, right), y.clamp(highest, lowest));
  }

  @override
  bool shouldRelayout(_PanelLayout oldDelegate) =>
      button != oldDelegate.button ||
      rtl != oldDelegate.rtl ||
      top != oldDelegate.top;
}
