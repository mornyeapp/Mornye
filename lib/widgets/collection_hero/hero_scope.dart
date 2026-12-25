import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, materialRefreshedLayout;

/// How a Material collection page sets its cover and its songs.
enum CollectionForm {
  /// The cover runs across an upright phone, over the songs.
  over,

  /// The cover and its title stand side by side, over the songs.
  side,

  /// The cover, its title and buttons keep a column of their own, and the
  /// songs scroll in one beside it.
  pane,
}

/// The form of the collection page around [context], from the size of its
/// pane. Null where the page keeps a small cover: a phone on its side, a
/// television and the Mornye style.
CollectionForm? collectionFormOf(BuildContext context) {
  if (!materialRefreshedLayout(context)) return null;
  final size = MediaQuery.sizeOf(context);
  if (materialPhoneLayout(context)) {
    return size.width < size.height && size.height >= collectionHeroMinHeight
        ? CollectionForm.over
        : null;
  }
  // An upright tablet has the height for the cover over the songs.
  final columns = size.width > size.height
      ? size.width >= 720
      : isDesktopPlatform && size.width >= 900;
  // The column does not scroll, so it needs the height for its buttons.
  return columns && size.height >= (isDesktopPlatform ? 480 : 560)
      ? CollectionForm.pane
      : CollectionForm.side;
}

/// Whether a collection page opens with the large cover, in any form.
bool collectionHeroLayout(BuildContext context) =>
    collectionFormOf(context) != null;

/// Whether a collection page has the room of a tablet or a computer, with the
/// large cover beside its details.
bool wideCollection(BuildContext context) =>
    switch (collectionFormOf(context)) {
      CollectionForm.side || CollectionForm.pane => true,
      CollectionForm.over || null => false,
    };

/// The shortest phone screen the wide cover is used on.
const collectionHeroMinHeight = 520.0;

/// The two columns of [CollectionForm.pane], from the page's leading edge.
@immutable
class CollectionColumns {
  const CollectionColumns._(this.start, this.side, this.songs, this.end);

  factory CollectionColumns.of(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight + barGap;
    final margin = marginOf(context);
    // Over its title, its buttons and the floating player.
    final room =
        size.height -
        top -
        playerRoom(context) -
        (isDesktopPlatform ? 140 : 164);
    final aside = wideInsetForWidth(
      size.width,
      contentMaxWidth: desktopContentMaxWidth,
    );
    final width = size.width - aside * 2;
    var side = math.min(math.min(412.0, width * 0.345), room);
    // A narrow column sets the buttons under the details.
    if (side < 330) side = math.min(side, room - 60);
    side = math.max(minSide, side);
    final start = aside + margin;
    return CollectionColumns._(
      start,
      side,
      start + side + (width > 1000 ? 48 : 36),
      aside + margin,
    );
  }

  static const minSide = 160.0;

  /// The room between the bar's row and what follows it.
  static const barGap = 8.0;

  /// What the floating player takes at the foot of the page. The same while no
  /// song plays, so the cover keeps its size when one starts.
  static double playerRoom(BuildContext context) =>
      96 + MediaQuery.viewPaddingOf(context).bottom;

  /// The margin of a wide page.
  static double marginOf(BuildContext context) =>
      isDesktopPlatform || MediaQuery.widthOf(context) >= 900 ? 24 : 28;

  /// Where the cover starts, and its side.
  final double start;
  final double side;

  /// Where the songs start, and the room after them.
  final double songs;
  final double end;

  @override
  bool operator ==(Object other) =>
      other is CollectionColumns &&
      start == other.start &&
      side == other.side &&
      songs == other.songs &&
      end == other.end;

  @override
  int get hashCode => Object.hash(start, side, songs, end);
}

/// The centring inset of a list on a collection page, which its own column
/// already gives it on a wide one.
double collectionListInset(BuildContext context) =>
    collectionFormOf(context) == CollectionForm.pane
    ? 0
    : wideListInset(context);

/// The room over the first row of a collection page's songs. Beside the cover
/// they start level with it.
double collectionSongsTopGap(BuildContext context) =>
    context.isMornye || collectionFormOf(context) == CollectionForm.pane
    ? 0
    : context.tokens.gapMd;

/// The side margin the lists of a collection page set themselves.
double get collectionListMargin => isDesktopPlatform ? 20 : 16;

/// One sliver under the header of a collection page, in the column of its
/// songs. It wraps the sliver in every form, so a resize keeps its state.
class CollectionSliver extends StatelessWidget {
  const CollectionSliver({super.key, required this.sliver, this.listMargin});

  final Widget sliver;

  /// The side margin [sliver] sets itself, [collectionListMargin] if null.
  final double? listMargin;

  @override
  Widget build(BuildContext context) {
    final form = collectionFormOf(context);
    // Without the large cover the lists keep the margin they always had.
    final margin = listMargin ?? (form == null ? 16.0 : collectionListMargin);
    final (start, end) = switch (form) {
      CollectionForm.pane => () {
        final columns = CollectionColumns.of(context);
        return (columns.songs, columns.end);
      }(),
      CollectionForm.side => () {
        final page = CollectionColumns.marginOf(context);
        return (page, page);
      }(),
      _ => (margin, margin),
    };
    return SliverPadding(
      padding: EdgeInsetsDirectional.only(
        start: start - margin,
        end: end - margin,
      ),
      sliver: PageColumn(
        active: form == CollectionForm.pane,
        margin: margin,
        child: sliver,
      ),
    );
  }
}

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
    this.form = CollectionForm.over,
    required super.child,
  });

  final HeroPlace place;
  final HeroScroll scroll;
  final CollectionForm form;

  static HeroScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeroScope>();

  static HeroPlace? placeOf(BuildContext context) => maybeOf(context)?.place;

  /// Details start at the cover's edge here, and are centered elsewhere.
  static TextAlign textAlignOf(BuildContext context) =>
      maybeOf(context) == null ? TextAlign.center : TextAlign.start;

  /// Fades [child] as the button from the corner takes its place in the bar.
  static Widget givesWay(BuildContext context, Widget child) {
    final scope = maybeOf(context);
    // A wide bar has room for the button before its actions.
    if (scope?.place != HeroPlace.bar || scope!.form != CollectionForm.over) {
      return child;
    }
    return FadeTransition(
      opacity: Animation.fromValueListenable(
        _Ride(scope.scroll),
        // Gone before the button's edge reaches it.
        transformer: (ride) => 1 - ((ride - 0.45) / 0.3).clamp(0.0, 1.0),
      ),
      child: child,
    );
  }

  @override
  bool updateShouldNotify(HeroScope oldWidget) =>
      place != oldWidget.place ||
      scroll != oldWidget.scroll ||
      form != oldWidget.form;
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
