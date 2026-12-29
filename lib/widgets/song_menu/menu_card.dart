part of 'song_menu_sheet.dart';

/// Shows [session] beside what it is about: a card with a phone's large
/// pieces on a tablet, a pointer's menu on a computer.
Future<Object?> _showBeside(
  BuildContext context,
  _Session session, {
  Offset? at,
  bool aboveEnd = false,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final position = at ?? contextMenuPositionBelow(context) ?? Offset.zero;
  final overlay = navigator.overlay?.context.findRenderObject();
  final point = overlay is RenderBox
      ? overlay.globalToLocal(position)
      : position;
  final pointer = isDesktopPlatform;
  return navigator.push<Object?>(
    _MenuRoute(
      point: point,
      dims: !pointer,
      still: !MaterialMotionScope.allows(context, MaterialMotionTier.mid),
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      menu: pointer
          ? _PointerMenu(session: session, point: point, aboveEnd: aboveEnd)
          : _MenuCard(session: session, point: point, aboveEnd: aboveEnd),
    ),
  );
}

/// A menu in the place it was asked for. A tap beside it closes it whatever
/// page it is on, and once it leaves the page under it takes taps at once.
class _MenuRoute extends PopupRoute<Object?> {
  _MenuRoute({
    required this.point,
    required this.dims,
    required this.still,
    required this.barrierLabel,
    required this.themes,
    required this.menu,
  });

  final Offset point;

  /// Whether the page under it dims, as under a sheet.
  final bool dims;
  final bool still;
  final CapturedThemes themes;
  final Widget menu;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration =>
      still ? Duration.zero : MotionPace.duration(_opening);

  @override
  Duration get reverseTransitionDuration =>
      still ? Duration.zero : MotionPace.duration(_leaving);

  static const _opening = Duration(milliseconds: 200);
  static const _leaving = Duration(milliseconds: 100);

  @override
  Widget buildModalBarrier() {
    if (!dims) {
      return ModalBarrier(
        semanticsLabel: barrierLabel,
        onDismiss: () => navigator?.maybePop(),
      );
    }
    return AnimatedModalBarrier(
      color: animation!.drive(
        ColorTween(
          begin: Colors.transparent,
          // The sheets' scrim, 32 % rounded to a whole alpha step.
          end: Colors.black.withAlpha(82),
        ),
      ),
      semanticsLabel: barrierLabel,
      onDismiss: () => navigator?.maybePop(),
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(
    _MenuTransition(
      animation: animation,
      point: point,
      still: still,
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: MaterialLocalizations.of(context).popupMenuLabel,
        child: menu,
      ),
    ),
  );
}

/// The spring keeps its own time. The route only tells it when to close.
class _MenuTransition extends StatusTransitionWidget {
  const _MenuTransition({
    required super.animation,
    required this.point,
    required this.still,
    required this.child,
  });

  final Offset point;
  final bool still;
  final Widget child;

  @override
  Widget build(BuildContext context) => still
      ? child
      : WideMenuTransition(
          origin: point,
          closing: animation.status == AnimationStatus.reverse,
          onClosed: () {},
          child: child,
        );
}

/// What a menu beside its row is drawn on: raised, with an edge that shows
/// over any page.
class _MenuSurface extends StatelessWidget {
  const _MenuSurface({
    required this.color,
    required this.radius,
    required this.child,
  });

  final Color color;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    key: const ValueKey('song-menu'),
    color: color,
    surfaceTintColor: Colors.transparent,
    elevation: 8,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: ControlSurface(color: color, onSheet: true, child: child),
  );
}

/// A tablet's menu: the pages of a phone's, at a finger's size, on a card
/// beside the row they are about.
class _MenuCard extends StatelessWidget {
  const _MenuCard({
    required this.session,
    required this.point,
    required this.aboveEnd,
  });

  final _Session session;
  final Offset point;
  final bool aboveEnd;

  static const _width = 400.0;
  static const _margin = 16.0;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final room = EdgeInsets.fromLTRB(
      math.max(media.viewPadding.left, _margin),
      math.max(media.viewPadding.top, _margin),
      math.max(media.viewPadding.right, _margin),
      math.max(
        math.max(media.viewPadding.bottom, media.viewInsets.bottom),
        _margin,
      ),
    );
    final width = math.min(_width, media.size.width - room.horizontal);
    return CustomSingleChildLayout(
      delegate: _CardPlace(
        point: point,
        width: width,
        room: room,
        aboveEnd: aboveEnd ? Directionality.of(context) : null,
      ),
      // What a page asks of the screen is the card: one narrow column, as on
      // a phone, with nothing of the system over it.
      child: MediaQuery(
        data: media.copyWith(
          size: Size(width, media.size.height - room.vertical),
          padding: EdgeInsets.zero,
          viewPadding: EdgeInsets.zero,
          viewInsets: EdgeInsets.zero,
        ),
        child: SettingsGroupOnSheet(
          child: _MenuSurface(
            color:
                Theme.of(context).bottomSheetTheme.backgroundColor ??
                Theme.of(context).colorScheme.surfaceContainerLow,
            radius: context.tokens.radiusSheet,
            child: SheetPageFrame(
              form: SheetPageForm.card,
              child: _SongMenuSheet(session: session),
            ),
          ),
        ),
      ),
    );
  }
}

/// Beside the finger and level with it, moved as far as the screen asks.
class _CardPlace extends SingleChildLayoutDelegate {
  const _CardPlace({
    required this.point,
    required this.width,
    required this.room,
    this.aboveEnd,
  });

  final Offset point;
  final double width;
  final EdgeInsets room;

  /// Set for a card above [point], its end edge on it, as a bar's menu.
  final TextDirection? aboveEnd;

  /// Clear of the finger that opened it.
  static const _beside = 24.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: math.max(0, constraints.maxHeight - room.vertical),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final last = size.width - room.right - childSize.width;
    final foot = size.height - room.bottom - childSize.height;
    Offset inside(double x, double y) => Offset(
      math.max(room.left, math.min(x, last)),
      y.clamp(room.top, math.max(room.top, foot)),
    );
    if (aboveEnd case final direction?) {
      return inside(
        direction == TextDirection.rtl ? point.dx : point.dx - childSize.width,
        point.dy - childSize.height,
      );
    }
    final right = point.dx + _beside;
    final left = point.dx - _beside - childSize.width;
    return inside(
      right > last && left >= room.left ? left : right,
      point.dy - childSize.height / 2,
    );
  }

  @override
  bool shouldRelayout(_CardPlace oldDelegate) =>
      point != oldDelegate.point ||
      width != oldDelegate.width ||
      room != oldDelegate.room ||
      aboveEnd != oldDelegate.aboveEnd;
}
