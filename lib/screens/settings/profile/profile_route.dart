import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart'
    show settingsPlaceNavigator;
import 'package:mornye/screens/settings/profile_settings_page.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/widgets/motion/grown_page_route.dart';

/// The profile, whose photo grows out of the small one it was opened from.
class ProfileRoute extends GrownPageRoute {
  ProfileRoute({required this.profile, this.from});

  /// The point where the profile background fully covers Settings.
  static const coveredAt = .42;

  final UserProfile profile;

  /// The small photo on the page below.
  final GlobalKey? from;

  /// Where the small photo is, in the page's own room.
  Rect? get source => placeOf(from?.currentContext?.findRenderObject());

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: ProfileSettingsPage(profile: profile, route: this),
  );
}

/// Opens the profile out of [from], where the places of Settings open.
/// Completes once it is gone again.
Future<void> openProfile(
  BuildContext context,
  UserProfile profile, {
  GlobalKey? from,
  ValueChanged<Animation<double>>? onOpening,
}) {
  final route = ProfileRoute(profile: profile, from: from);
  settingsPlaceNavigator(context).push(route);
  onOpening?.call(route.opening);
  return route.completed;
}
