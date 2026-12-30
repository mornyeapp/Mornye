import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/repo/shelf/shelf_extension_page.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart'
    show settingsPlaceNavigator;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/motion/grown_page_route.dart';

/// Whether the living picture stands beside the list, and not above it.
bool shelfBeside(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width >= 740 && (isDesktopPlatform || size.width > size.height);
}

/// How wide the picture is beside a list, in a pane of [width].
double shelfPictureWidth(double width) =>
    (width * (width < 1000 ? .4 : .43)).roundToDouble();

/// The room between the picture and the list beside it.
const double shelfPictureGap = 28;

/// What stays free under the picture beside a list, for the player that
/// floats there.
double shelfPictureFoot(BuildContext context) =>
    math.max(24, context.navBarBottomInset + 14);

/// How much is seen of the living picture and of the line under it on the
/// page of extensions, where the list or the search takes their room.
typedef ShelfPictureLook = ({double picture, double line});

/// The picture height follows the scroll. The icon also follows the
/// entrance of the name, even on a quick trip back.
typedef ShelfReturn = ({
  double opening,
  double scroll,
  double list,
  double entrance,
});

/// The page that extensions open from, which the page of one grows out of
/// and goes back to.
abstract interface class ShelfPlaces {
  /// The living picture as it stands on that page.
  RenderObject? get picture;

  /// How that picture looks there now.
  ShelfPictureLook get pictureLook;

  /// The icon of the extension called [id] in its row, while it has one.
  RenderObject? iconOf(String id);

  /// [route] opens, for that page to hand the picture over.
  void opened(ShelfRoute route);
}

/// Opens the page of the extension called [id].
Future<void> openShelfItem(
  BuildContext context,
  String id, {
  RepoExtension? offer,
  required ShelfPlaces places,
  ShelfReturn? resume,
}) {
  final route = ShelfRoute(
    id: id,
    offer: offer,
    places: places,
    resume: resume,
  );
  final closed = settingsPlaceNavigator(context).push(route);
  places.opened(route);
  return closed;
}

/// The page of one extension. The living picture grows from its card into
/// the head of the page, and the icon flies there from its row.
class ShelfRoute extends GrownPageRoute {
  ShelfRoute({required this.id, this.offer, required this.places, this.resume});

  final String id;
  final RepoExtension? offer;
  final ShelfPlaces places;
  final ShelfReturn? resume;
  static const coveredAt = .42;

  @override
  double get initialOpening => resume?.opening ?? 0;

  ValueGetter<ShelfReturn>? currentView;

  ShelfReturn? takeReturn() {
    if (slides) return null;
    final view = currentView?.call();
    if (view == null || takeOpening(coveredAt: coveredAt) == null) return null;
    return view;
  }

  Rect? _picture;
  Rect? _icon;

  /// Whether this page covers the one below, which then has no place for
  /// anything: it may even have turned with the tablet.
  bool get _resting => animation?.isCompleted ?? false;

  /// Where the picture is on the page below, in this page's own room. While
  /// that page is not laid out, the last place it was in. A list that has
  /// gone up leaves it a place without height, to fold away to.
  Rect? get pictureRect => _resting && _picture != null
      ? _picture
      : _picture = placeOf(places.picture, folded: true) ?? _picture;

  /// Where the icon is in its row.
  Rect? get iconRect => _icon = placeOf(places.iconOf(id)) ?? _icon;

  @override
  Widget buildContent(BuildContext context) =>
      ShelfExtensionPage(id: id, offer: offer, route: this);
}
