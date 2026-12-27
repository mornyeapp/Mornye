import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/place_tabs.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// Where the tiles stand on the first page of Settings, from its top: groups
/// of tiles, each opened by a wide one.
class PlaceGrid {
  const PlaceGrid._(this.tiles, this.width, this.height);

  /// [places] over [width]. A phone has the wide tile over pairs of others; a
  /// page with more room has each group in a row, and shares [height] out.
  factory PlaceGrid(
    List<SettingsPlace> places,
    double width, {
    required double height,
    required bool phone,
    double extra = 0,
  }) {
    final gap = phone ? 8.0 : 12.0;
    final most = math.max(2, ((width + gap) / (_least + gap)).floor());
    final pairs = most < 4;
    final rows = <List<SettingsPlace>>[];
    for (final place in places) {
      final row = rows.lastOrNull;
      if (row == null || place.leads || _shares(row) + 1 > (pairs ? 2 : most)) {
        rows.add([place]);
      } else {
        row.add(place);
      }
    }
    final room = (height - gap * (rows.length - 1)) / math.max(1, rows.length);
    final tiles = <SettingsPlace, Rect>{};
    var top = 0.0;
    for (final row in rows) {
      final shares = _shares(row);
      final one = (width - gap * (shares - 1)) / shares;
      final tall = pairs
          ? (row.first == SettingsPlace.appearance
                    ? 182
                    : row.first.leads
                    ? 126
                    : 166) *
                (phone ? 1.0 : 1.2)
          : room.clamp(180.0, 250.0);
      var left = 0.0;
      for (final place in row) {
        final share = _share(place);
        final wide = one * share + gap * (share - 1);
        tiles[place] = Rect.fromLTWH(left, top, wide, tall + extra);
        left += wide + gap;
      }
      top += tall + extra + gap;
    }
    return PlaceGrid._(tiles, width, math.max(0, top - gap));
  }

  /// The least a tile in a row with others is wide.
  static const double _least = 150;

  static int _share(SettingsPlace place) => place.leads ? 2 : 1;
  static int _shares(List<SettingsPlace> row) =>
      row.fold(0, (sum, place) => sum + _share(place));

  final Map<SettingsPlace, Rect> tiles;
  final double width;
  final double height;

  /// The room of [place], or null while this device has nothing in it.
  Rect? operator [](SettingsPlace place) => tiles[place];

  /// Whether [place]'s tile is long enough for its picture to stand beside
  /// its words: a wide one, or one that has the room of others with it.
  bool isBroad(SettingsPlace place) {
    final tile = tiles[place];
    if (place.leads || tile == null) return place.leads;
    return tile.width > tile.height * 1.9 && tile.width > width * .48;
  }
}

/// The margin of Settings, on its first page and inside a place.
double placeMargin({required bool phone}) => phone ? 16 : 24;

/// The head of an open place above its options: the bar, the picture that
/// gives way as the list goes up, and the parts under it where it has more
/// than one.
class PlaceHead {
  const PlaceHead({
    required this.top,
    required this.phone,
    this.tabs = true,
    this.scrolls = false,
  });

  /// The status bar over the page.
  final double top;
  final bool phone;
  final bool tabs;

  /// Whether the picture goes away with the options instead of shrinking: it
  /// has controls of its own.
  final bool scrolls;

  static const double bar = 64;
  static const double _aboveTabs = 10;
  static const double _underTabs = 12;

  double get _tall => scrolls
      ? 352
      : phone
      ? 226
      : 340;
  double get _short => scrolls
      ? 0
      : phone
      ? 128
      : 190;

  double get pictureTop => top + bar;
  double get _rest =>
      pictureTop + _aboveTabs + (tabs ? PlaceTabs.height + _underTabs : 0);
  double get max => _rest + _tall;
  double get min => _rest + _short;

  /// How far the list moves before the picture is at its smallest.
  double get travel => _tall - _short;

  Rect picture(double width, double shrunk) {
    final margin = placeMargin(phone: phone);
    final gone = shrunk.clamp(0.0, travel);
    return Rect.fromLTWH(
      margin,
      pictureTop - (scrolls ? gone : 0),
      width - margin * 2,
      _tall - (scrolls ? 0 : gone),
    );
  }
}

/// An open place beside the navigation: its picture, its name and a small
/// button for every place at the start, its options at the end.
class PlaceSide {
  factory PlaceSide(
    Size size,
    EdgeInsets padding, {
    required List<SettingsPlace> places,
    required bool tabs,
  }) {
    const margin = 24.0;
    final computer = isDesktopPlatform;
    final wide = math.min(440.0, size.width * .36);
    final top = padding.top + (computer ? 72 : 76);
    final floor = size.height - padding.bottom - 20;
    final room = floor - top;
    // Two rows where a finger or a pointer still finds each button.
    final columns = (wide + _slotGap) / (computer ? 42 : 48) >= 9 ? 9 : 6;
    final rows = (places.length / columns).ceil();
    final buttons = rows * (_slotHeight + _slotGap) + 8;
    // A phone on its side has room for the picture alone.
    final names = room >= 230;
    final switches = room >= _names + buttons + 150;
    final picture = math.min(
      wide * 1.04,
      room - (names ? _names : 0) - (switches ? buttons : 0),
    );
    final start = margin + wide + (size.width > 1000 ? 28 : 16);
    return PlaceSide._(
      places: places,
      columns: columns,
      picture: Rect.fromLTWH(margin, top, wide, math.max(80, picture)),
      names: names,
      switches: switches,
      listLeft: start,
      listWidth: math.min(912, size.width - start - 8),
      barTop: padding.top + (computer ? 8 : 10),
      tabsTop: top,
      tabs: tabs,
    );
  }

  const PlaceSide._({
    required this.places,
    required this.columns,
    required this.picture,
    required this.names,
    required this.switches,
    required this.listLeft,
    required this.listWidth,
    required this.barTop,
    required this.tabsTop,
    required this.tabs,
  });

  static const double _names = 82;
  static const double _slotGap = 4;
  static const double _slotHeight = 48;

  final List<SettingsPlace> places;
  final int columns;
  final Rect picture;

  /// Whether the name stands under the picture, and the buttons under it.
  final bool names;
  final bool switches;

  /// The list with the 16 dp its groups keep on either side.
  final double listLeft;
  final double listWidth;
  final double barTop;
  final double tabsTop;
  final bool tabs;

  double get listTop => tabsTop + (tabs ? PlaceTabs.height + 10 : 0);

  Rect slot(SettingsPlace place) {
    final index = math.max(0, places.indexOf(place));
    final width = (picture.width - _slotGap * (columns - 1)) / columns;
    return Rect.fromLTWH(
      picture.left + index % columns * (width + _slotGap),
      switches
          ? picture.bottom +
                (names ? _names : 0) +
                6 +
                index ~/ columns * (_slotHeight + _slotGap)
          : picture.bottom - _slotHeight,
      width,
      _slotHeight,
    );
  }
}
