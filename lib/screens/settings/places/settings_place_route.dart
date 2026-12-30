import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/screens/settings/places/place_parts.dart'
    show settingsPartPage;
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_page.dart';
import 'package:mornye/screens/settings/settings_tab.dart' show SettingsTab;
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/motion/grown_page_route.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Whether an open place stands beside the navigation, with its picture at
/// the side of its options: a computer with room for both, and a tablet on
/// its side.
bool settingsPlaceBeside(BuildContext context) {
  final width = MediaQuery.widthOf(context);
  return isDesktopPlatform
      ? width >= _computerBesideWidth
      : useMaterialNavigationRailForWidth(width);
}

/// The narrowest pane of a computer that holds a picture beside its options.
const _computerBesideWidth = 480.0;

/// Where a place opens: over the bar at the bottom of a phone or an upright
/// tablet, and in the pane beside a rail or on a computer.
NavigatorState settingsPlaceNavigator(BuildContext context) => Navigator.of(
  context,
  rootNavigator: !isDesktopPlatform && !settingsPlaceBeside(context),
);

/// The tiles, which a place grows out of and goes back to.
abstract interface class PlaceTiles {
  /// Where the tile of [place] is in [within], or null while it has no place.
  Rect? rectOf(SettingsPlace place, RenderObject within);

  /// The tile's layout size, unaffected by the press and release transform.
  Size? sizeOf(SettingsPlace place);

  /// Whether the tile of [place] has its picture beside its words.
  bool isBroad(SettingsPlace place);

  /// How much of the tile is visible during the grid's entrance.
  double arrivalOf(SettingsPlace place);

  /// [route] opens, for the tiles to make room as it does.
  void opened(SettingsPlaceRoute route);
}

typedef PlaceReturn = ({double opening, double scroll, SettingsPart part});

/// Opens [place] at [part], or at the row a search names by [target]. With
/// [tiles] the page grows out of its tile; [instead] takes the turn of the
/// place that is open.
Future<void> openSettingsPlace(
  BuildContext context,
  SettingsPlace place, {
  SettingsPart? part,
  String? target,
  PlaceTiles? tiles,
  PlaceReturn? resume,
  bool instead = false,
}) {
  final route = SettingsPlaceRoute(
    place: place,
    part: part,
    target: target,
    tiles: tiles,
    resume: resume,
  );
  final navigator = settingsPlaceNavigator(context);
  final closed = instead
      ? navigator.pushReplacement(route)
      : navigator.push(route);
  tiles?.opened(route);
  return closed;
}

/// Opens the part of Settings that holds [part]'s options: in its place in
/// the refreshed look, and elsewhere as [page].
Future<void> openSettingsPart(
  BuildContext context,
  SettingsPart part, {
  String? target,
  required WidgetBuilder page,
}) => materialRefreshedLayout(context)
    ? openSettingsPlace(context, part.place, part: part, target: target)
    : pushPage<void>(context, (context) {
        final child = page(context);
        return target == null
            ? child
            : SettingsSearchHighlightScope(targetLabel: target, child: child);
      });

/// Leaves [route] once the frame is drawn: the style chosen meanwhile has no
/// places. [part] stays open as a page of that style, or without one the
/// page below shows.
void leaveSettingsPlaces(Route<Object?> route, {SettingsPart? part}) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final navigator = route.navigator;
    if (navigator == null || !route.isActive) return;
    // A wide window of a computer has the page beside its categories.
    final width = navigator.context.size?.width ?? 0;
    if (part == null ||
        isDesktopPlatform && width >= SettingsTab.listDetailMinWidth) {
      navigator.removeRoute(route);
    } else {
      navigator.replace(
        oldRoute: route,
        newRoute: slidePageRoute<void>(
          page: MornyeSettingsTheme(child: settingsPartPage(part)),
        ),
      );
    }
  });
}

/// A place of Settings. Its picture grows out of the tile it was opened
/// from, and a finger can put it back.
class SettingsPlaceRoute extends GrownPageRoute {
  SettingsPlaceRoute({
    required SettingsPlace place,
    this.part,
    this.target,
    this.tiles,
    this.resume,
  }) : place = ValueNotifier(place);

  /// The open place: beside a rail another one can take its turn.
  final ValueNotifier<SettingsPlace> place;
  final SettingsPart? part;
  final String? target;
  final PlaceTiles? tiles;
  final PlaceReturn? resume;

  /// On the way back the grid answers again once the rows are gone.
  static const coveredAt = .5;

  @override
  double get initialOpening => resume?.opening ?? 0;

  ValueGetter<({double scroll, SettingsPart part})>? currentView;

  PlaceReturn? takeReturn() {
    final view = currentView?.call();
    final opening = takeOpening(coveredAt: coveredAt);
    if (opening == null) return null;
    return (
      opening: opening,
      scroll: view?.scroll ?? 0,
      part: view?.part ?? place.value.parts.first,
    );
  }

  /// Opens the search of the page, while there is one.
  VoidCallback? onSearch;

  /// Opens the search over this place, unless another page covers it.
  bool search() {
    if (!isCurrent || onSearch == null) return false;
    onSearch!();
    return true;
  }

  /// Where the tile of [place] is, in the page's own room.
  Rect? tileRect(SettingsPlace place) {
    final within = navigator?.context.findRenderObject();
    return within == null ? null : tiles?.rectOf(place, within);
  }

  /// At zero the grid still paints the original. A tap during its entrance
  /// hands over the partial fade along with the position and size.
  double tileOpacity(SettingsPlace place) {
    final open = opening.value;
    if (open <= 0) return 0;
    if (open >= 1) return 1;
    final arrived = tiles?.arrivalOf(place) ?? 1;
    return arrived + (1 - arrived) * open;
  }

  @override
  Widget buildContent(BuildContext context) => SettingsPlacePage(route: this);

  @override
  void dispose() {
    place.dispose();
    super.dispose();
  }
}
