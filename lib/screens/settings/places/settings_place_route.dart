import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/screens/settings/places/place_parts.dart'
    show settingsPartPage;
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_page.dart';
import 'package:mornye/screens/settings/settings_tab.dart' show SettingsTab;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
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

  /// Whether the tile of [place] has its picture beside its words.
  bool isBroad(SettingsPlace place);

  /// [route] opens, for the tiles to make room as it does.
  void opened(SettingsPlaceRoute route);
}

/// Opens [place] at [part], or at the row a search names by [target]. With
/// [tiles] the page grows out of its tile; [instead] takes the turn of the
/// place that is open.
Future<void> openSettingsPlace(
  BuildContext context,
  SettingsPlace place, {
  SettingsPart? part,
  String? target,
  PlaceTiles? tiles,
  bool instead = false,
}) {
  final route = SettingsPlaceRoute(
    place: place,
    part: part,
    target: target,
    tiles: tiles,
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
class SettingsPlaceRoute extends PageRoute<void>
    with SteadyStartRoute<void>
    implements SwipedBackRoute {
  SettingsPlaceRoute({
    required SettingsPlace place,
    this.part,
    this.target,
    this.tiles,
  }) : place = ValueNotifier(place);

  /// The open place: beside a rail another one can take its turn.
  final ValueNotifier<SettingsPlace> place;
  final SettingsPart? part;
  final String? target;
  final PlaceTiles? tiles;

  /// How far the page is open, past 1 where the spring runs over.
  Animation<double> get opening => controller!.view;

  /// Opens the search of the page, while there is one.
  VoidCallback? onSearch;

  bool _held = false;

  /// Opens the search over this place, unless another page covers it.
  bool search() {
    if (!isCurrent || onSearch == null) return false;
    onSearch!();
    return true;
  }

  bool get _still => MediaQuery.disableAnimationsOf(navigator!.context);

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration =>
      _still ? Duration.zero : const Duration(milliseconds: 600);

  static final _open = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 150,
    ratio: .88,
  );
  static final _close = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 210,
    ratio: 1,
  );

  @override
  Simulation? createSimulation({required bool forward}) {
    if (_still) return null;
    return SpringSimulation(
      MotionPace.spring(forward ? _open : _close),
      controller!.value,
      forward ? 1 : 0,
      0,
      tolerance: const Tolerance(distance: .002, velocity: .02),
      snapToEnd: true,
    );
  }

  /// A finger draws the page back toward its tile, [opened] of it left.
  void holdAt(double opened) {
    if (!isCurrent) return;
    if (!_held) {
      _held = true;
      navigator!.didStartUserGesture();
    }
    controller!.value = opened;
  }

  /// The finger let go: the page closes, or stands again.
  void letGo({required bool close}) {
    if (!_held) return;
    _held = false;
    final navigator = this.navigator!;
    if (close && isCurrent) {
      navigator.pop();
    } else if (isActive && !_still) {
      controller!.animateWith(createSimulation(forward: true)!);
    } else if (isActive) {
      controller!.value = 1;
    }
    navigator.didStopUserGesture();
  }

  @override
  double backSwipeValue(double progress) =>
      1 - .42 * Curves.easeOutCubic.transform(progress.clamp(0.0, 1.0));

  /// Where the tile of [place] is, in the page's own room.
  Rect? tileRect(SettingsPlace place) {
    final within = navigator?.context.findRenderObject();
    return within == null ? null : tiles?.rectOf(place, within);
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: SettingsPlacePage(route: this),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;

  @override
  void dispose() {
    place.dispose();
    super.dispose();
  }
}
