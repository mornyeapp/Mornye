import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart'
    show settingsPlaceNavigator;
import 'package:mornye/screens/settings/profile_settings_page.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/widgets/motion/grown_page_route.dart';
import 'package:mornye/widgets/profile_avatar.dart' show settingsPhotoSize;

/// The profile, whose photo grows out of the small one it was opened from.
class ProfileRoute extends GrownPageRoute {
  ProfileRoute({
    required this.profile,
    this.from,
    this.photoSize = settingsPhotoSize,
  });

  /// The point where the profile background fully covers Settings.
  static const coveredAt = .42;

  final UserProfile profile;

  /// The small photo on the page below.
  final GlobalKey? from;

  /// The size of that photo, which stands in at once on the way.
  final double photoSize;

  /// Where the small photo is, in the page's own room.
  Rect? get source => placeOf(from?.currentContext?.findRenderObject());

  @override
  Widget buildContent(BuildContext context) =>
      ProfileSettingsPage(profile: profile, route: this);
}

/// Opens the profile out of [from], where the places of Settings open.
/// Completes once it is gone again.
Future<void> openProfile(
  BuildContext context,
  UserProfile profile, {
  GlobalKey? from,
  ValueChanged<Animation<double>>? onOpening,
}) {
  final photo = from?.currentContext?.size?.shortestSide;
  final route = ProfileRoute(
    profile: profile,
    from: from,
    photoSize: photo ?? settingsPhotoSize,
  );
  settingsPlaceNavigator(context).push(route);
  onOpening?.call(route.taken);
  return route.completed;
}
