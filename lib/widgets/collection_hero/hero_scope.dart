import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// Whether a collection page opens with its cover across the screen: a
/// Material phone held upright, tall enough for the cover and a few rows.
bool collectionHeroLayout(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return materialPhoneLayout(context) &&
      size.width < size.height &&
      size.height >= collectionHeroMinHeight;
}

/// The shortest screen the wide cover is used on.
const collectionHeroMinHeight = 520.0;

/// How far the page has scrolled its cover away, for the parts that follow
/// it by paint alone: the header sets it while it lays out.
class HeroScroll extends ChangeNotifier {
  double _along = 0;
  double _ride = 0;
  double _roll = 0;

  /// From the whole cover at 0 to its small shape in the bar at 1.
  double get along => _along;

  /// From 0 to 1 while the button leaves the corner for the bar.
  double get ride => _ride;

  /// How far the button in the corner has rolled, in radians.
  double get roll => _roll;

  void update({
    required double along,
    required double ride,
    required double roll,
  }) {
    if (along == _along && ride == _ride && roll == _roll) return;
    _along = along;
    _ride = ride;
    _roll = roll;
    notifyListeners();
  }
}

/// Where a page's action buttons are being built: its one main action sits in
/// the corner of the cover, the others in a row beside the details.
enum HeroPlace { corner, row, details, bar }

/// Tells a page's own header widgets that they are part of the wide cover.
class HeroScope extends InheritedWidget {
  const HeroScope({
    super.key,
    required this.place,
    required this.scroll,
    required super.child,
  });

  final HeroPlace place;
  final HeroScroll scroll;

  static HeroScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeroScope>();

  static HeroPlace? placeOf(BuildContext context) => maybeOf(context)?.place;

  /// Details start at the cover's edge here, and are centered elsewhere.
  static TextAlign textAlignOf(BuildContext context) =>
      maybeOf(context) == null ? TextAlign.center : TextAlign.start;

  /// Fades [child] as the button from the corner takes its place in the bar.
  static Widget givesWay(BuildContext context, Widget child) {
    final scope = maybeOf(context);
    if (scope?.place != HeroPlace.bar) return child;
    return FadeTransition(
      opacity: Animation.fromValueListenable(
        _Ride(scope!.scroll),
        // Gone before the button's edge reaches it.
        transformer: (ride) => 1 - ((ride - 0.45) / 0.3).clamp(0.0, 1.0),
      ),
      child: child,
    );
  }

  @override
  bool updateShouldNotify(HeroScope oldWidget) =>
      place != oldWidget.place || scroll != oldWidget.scroll;
}

class _Ride extends ValueListenable<double> {
  const _Ride(this.scroll);

  final HeroScroll scroll;

  @override
  double get value => scroll.ride;

  @override
  void addListener(VoidCallback listener) => scroll.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => scroll.removeListener(listener);
}
