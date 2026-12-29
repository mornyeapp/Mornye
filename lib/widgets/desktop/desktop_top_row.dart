import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';

/// Tells the pages below how far their right edge is from the window's:
/// an inspector or the navigation beside them already keeps them that much
/// clear of the window buttons.
class DesktopWindowButtonRoom extends InheritedWidget {
  const DesktopWindowButtonRoom({
    super.key,
    required this.rightInset,
    required super.child,
  });

  final double rightInset;

  static double _insetOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<DesktopWindowButtonRoom>()
          ?.rightInset ??
      0;

  /// The width to keep free at the right end of the top row, in the app's
  /// logical pixels; 0 with a native title bar.
  static double of(BuildContext context) {
    if (!desktopOwnTitleBarFor(context)) return 0;
    return math.max(
      0,
      desktopWindowButtonsRoom / AdaptiveUiScale.of(context) -
          _insetOf(context),
    );
  }

  /// [child] as a pane of the page around it, whose right edge is
  /// [rightInset] from that page's.
  static Widget pane(
    BuildContext context, {
    required double rightInset,
    required Widget child,
  }) => desktopOwnTitleBarPlatform
      ? DesktopWindowButtonRoom(
          rightInset: _insetOf(context) + rightInset,
          child: child,
        )
      : child;

  /// [of] for the trailing end of the row, which in a right-to-left
  /// language is the end without the buttons.
  static double trailingOf(BuildContext context) =>
      Directionality.of(context) == TextDirection.rtl ? 0 : of(context);

  /// [of] for the leading end of the row.
  static double leadingOf(BuildContext context) =>
      Directionality.of(context) == TextDirection.rtl ? of(context) : 0;

  /// The width of a toolbar's search field: [width], or what [buttons]
  /// beside it, the window's own and a Mornye title leave in a narrow pane.
  static double searchWidth(
    BuildContext context, {
    double width = 220,
    int buttons = 1,
  }) {
    final title = context.isMornye ? 136 : 40;
    return (MediaQuery.sizeOf(context).width -
            of(context) -
            buttons * 48 -
            title)
        .clamp(math.min(96, width), width);
  }

  @override
  bool updateShouldNotify(DesktopWindowButtonRoom oldWidget) =>
      rightInset != oldWidget.rightInset;
}

/// Keeps a page's toolbar clear of the window buttons: an app bar insets
/// its buttons by the padding set here, while its background still runs to
/// the window's edge.
class DesktopTopRow extends StatelessWidget {
  const DesktopTopRow({super.key, this.trailing = 0, required this.child});

  /// The room the toolbar already leaves at its trailing end.
  final double trailing;

  /// An app bar, also as a sliver.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!desktopOwnTitleBarPlatform) return child;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final room = math.max(
      0.0,
      DesktopWindowButtonRoom.of(context) - (rtl ? 0 : trailing),
    );
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(right: media.padding.right + room),
      ),
      child: child,
    );
  }
}

/// Starts a page's scrollbar under the window buttons where its end of the
/// page reaches the top edge below them. [scrollbar] insets its track by the
/// [MediaQuery] padding, which [child] keeps as it was.
class DesktopScrollbarRoom extends StatefulWidget {
  const DesktopScrollbarRoom({
    super.key,
    required this.scrollbar,
    required this.child,
  });

  final Widget Function(BuildContext context, Widget child) scrollbar;
  final Widget child;

  @override
  State<DesktopScrollbarRoom> createState() => _DesktopScrollbarRoomState();
}

class _DesktopScrollbarRoomState extends State<DesktopScrollbarRoom> {
  /// The list's top in its page, null before the first layout.
  double? _top;

  void _measure(Duration _) {
    if (!mounted) return;
    final box = context.findRenderObject();
    // Within the route, so a page sliding in reports its settled place.
    final page = ModalRoute.of(context)?.subtreeContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero, ancestor: page).dy;
    if (top != _top) setState(() => _top = top);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    var covered = 0.0;
    if (DesktopWindowButtonRoom.trailingOf(context) > 0) {
      WidgetsBinding.instance.addPostFrameCallback(_measure);
      covered = math.max(0, desktopTitleBarHeightFor(context) - (_top ?? 0));
    }
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(
          top: math.max(media.padding.top, covered),
        ),
      ),
      child: Builder(
        builder: (context) => widget.scrollbar(
          context,
          MediaQuery(data: media, child: widget.child),
        ),
      ),
    );
  }
}

/// Softens a picture under the window buttons with [color], the tone of the
/// page under it, so they stay legible on any picture. Place it in a [Stack]
/// over the picture.
class DesktopWindowButtonShade extends StatelessWidget {
  const DesktopWindowButtonShade({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final room = DesktopWindowButtonRoom.of(context);
    if (room == 0) return const SizedBox.shrink();
    final height = desktopTitleBarHeightFor(context) * 1.8;
    return Positioned(
      top: 0,
      right: 0,
      child: IgnorePointer(
        // A round gradient, stretched over the row of buttons.
        child: Transform.scale(
          scaleX: room * 1.6 / height,
          alignment: Alignment.topRight,
          child: SizedBox.square(
            dimension: height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment.topRight,
                  radius: 1,
                  colors: [
                    color.withValues(alpha: 0.7),
                    color.withValues(alpha: 0.5),
                    color.withValues(alpha: 0),
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [DesktopTopRow] around a [Scaffold]'s app bar.
class DesktopTopRowBar extends DesktopTopRow implements PreferredSizeWidget {
  const DesktopTopRowBar({super.key, required PreferredSizeWidget bar})
    : _bar = bar,
      super(child: bar);

  final PreferredSizeWidget _bar;

  @override
  Size get preferredSize => _bar.preferredSize;
}

/// A page above the shell whose own bar is the window's top row, so it takes
/// back the row that dialogs and plain pages keep free above them. [color]
/// is what shows at its top, under the window buttons.
class DesktopTopRowPage extends StatelessWidget {
  const DesktopTopRowPage({
    super.key,
    required this.color,
    required this.child,
  });

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => desktopOwnTitleBarPlatform
      ? DesktopTitleBarColor(
          layer: 3,
          ownTitleBarOnly: true,
          color: color,
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: child,
          ),
        )
      : child;
}
