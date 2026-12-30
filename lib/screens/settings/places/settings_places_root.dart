import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/screens/settings/places/place_facts.dart';
import 'package:mornye/screens/settings/places/place_geometry.dart';
import 'package:mornye/screens/settings/places/place_keys.dart';
import 'package:mornye/screens/settings/places/place_motion.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/place_tile.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/screens/settings/places/settings_place_search.dart';
import 'package:mornye/screens/settings/places/settings_profile_card.dart';
import 'package:mornye/screens/settings/profile/profile_route.dart';
import 'package:mornye/services/cache_overview.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/grown_page_route.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/theme_reveal.dart';
import 'package:mornye/widgets/transition_tap_guard.dart';

/// The first page of Settings in the refreshed Material look: a tile for each
/// place, with a picture of how it is set now.
class SettingsPlacesRoot extends ConsumerStatefulWidget {
  const SettingsPlacesRoot({super.key, this.asPage = false});

  /// Whether Settings was opened over another page instead of as a tab.
  final bool asPage;

  @override
  ConsumerState<SettingsPlacesRoot> createState() => _SettingsPlacesRootState();
}

class _SettingsPlacesRootState extends ConsumerState<SettingsPlacesRoot>
    with SingleTickerProviderStateMixin
    implements PlaceTiles {
  final _keys = {for (final place in SettingsPlace.values) place: GlobalKey()};
  final _tiles = <SettingsPlace, _Tile>{};
  double? _tileViewport;

  // A new route changes the animations around every tile. Keep the tiles
  // themselves unless their data or geometry changed. Theme, locale and
  // visibility still reach the mounted elements through their dependencies.
  _Tile _tileFor(
    SettingsPlace place, {
    required String fact,
    required bool broad,
    required bool wide,
    required Rect bounds,
  }) {
    final tile = _tiles[place];
    if (tile != null &&
        tile.fact == fact &&
        tile.broad == broad &&
        tile.wide == wide &&
        tile.bounds == bounds) {
      return tile;
    }
    return _tiles[place] = _Tile(
      anchor: _keys[place]!,
      place: place,
      fact: fact,
      broad: broad,
      wide: wide,
      bounds: bounds,
      onTap: () {
        // A second finger can change tabs while this tile is held.
        if (!_inFront) return;
        HapticFeedback.selectionClick();
        _open(place);
      },
    );
  }

  /// The tiles coming in when Settings opens.
  late final _entrance = AnimationController(
    vsync: SteadyStartTicks(this, smoothGaps: true),
    duration: MotionPace.duration(const Duration(milliseconds: 1000)),
  );
  Timer? _measuring;
  PlaceGrid? _grid;

  /// The place that is open. Only the tiles are built again for it.
  final _opened = ValueNotifier<SettingsPlaceRoute?>(null);
  SettingsPlaceRoute? get _route => _opened.value;

  /// How far it has taken the page, for what leaves with the tiles.
  final _taken = ProxyAnimation(kAlwaysDismissedAnimation);
  final _covered = ValueNotifier(false);

  // A reversing route already lets taps reach the page below. Wait until
  // its controls have left, including for a press held through that point.
  void _watchCover() =>
      _covered.value = _taken.value >= SettingsPlaceRoute.coveredAt;

  late final _titleOpacity = _TileOpacity(
    kAlwaysCompleteAnimation,
    _taken,
    false,
  );

  /// Gone before the card or a tile that moves up gets under the title.
  late final _titleGround = _taken.drive(const _TitleGround());

  /// How many tiles are built, in their order.
  final _built = ValueNotifier(0);

  // Each tile is unseen until its rise begins. One a frame, and always
  // before its turn, keeps them all out of the first frame of the page.
  void _buildNext() {
    final now = _entrance.value;
    var due = _built.value + 1;
    while (due < SettingsPlace.values.length && _riseStart(due) <= now) {
      due++;
    }
    _built.value = due;
    if (due >= SettingsPlace.values.length) {
      _entrance.removeListener(_buildNext);
    }
  }

  /// The button or field that the search grows out of.
  final _searchFrom = GlobalKey();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _entrance.addListener(_buildNext);
    _taken.addListener(_watchCover);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_entrance.isCompleted) unawaited(_entrance.forward());
      // The sizes under Storage wait until the page has settled.
      _measuring = Timer(const Duration(milliseconds: 1200), () {
        if (mounted) {
          unawaited(ref.read(cacheOverviewProvider.notifier).ensure());
        }
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_entrance.isCompleted &&
        !MaterialMotionScope.allows(
          context,
          MaterialMotionTier.mid,
          MotionArea.pages,
        )) {
      _entrance.value = 1;
    }
    ShellNavigationService.registerPageSearch(owner: this, open: _pageSearch);
    ShellNavigationService.registerSettingsDetailNavigator(
      owner: this,
      navigator: () => mounted ? Navigator.maybeOf(context) : null,
    );
  }

  @override
  void dispose() {
    ShellNavigationService.unregisterPageSearch(this);
    ShellNavigationService.unregisterSettingsDetailNavigator(this);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _measuring?.cancel();
    _entrance.dispose();
    _taken.removeListener(_watchCover);
    _taken.parent = null;
    _covered.dispose();
    _opened.dispose();
    _built.dispose();
    super.dispose();
  }

  /// Asks about the route from below the root. Asked with its own context,
  /// every push and pop would build the whole page again.
  final _inside = GlobalKey();

  bool get _ticking {
    final inside = _inside.currentContext;
    return inside != null && TickerMode.valuesOf(inside).enabled;
  }

  /// Whether this page is the one in front.
  bool get _inFront =>
      !_covered.value &&
      _ticking &&
      (ModalRoute.of(_inside.currentContext!)?.isCurrent ?? false);

  bool _pageSearch() {
    if (!_ticking) return false;
    if (_inFront) {
      unawaited(_search());
      return true;
    }
    return _route?.search() ?? false;
  }

  bool _onKey(KeyEvent event) {
    if (!_inFront || !settingsPlaceBeside(context)) return false;
    final place = placeForKey(event, settingsPlaces(ref));
    if (place == null) return false;
    _open(place);
    return true;
  }

  @override
  Rect? rectOf(SettingsPlace place, RenderObject within) {
    final box = _keys[place]?.currentContext?.findRenderObject();
    return GrownPageRoute.boundsOf(box, within: within);
  }

  @override
  Size? sizeOf(SettingsPlace place) => _grid?[place]?.size;

  @override
  bool isBroad(SettingsPlace place) => _grid?.isBroad(place) ?? place.leads;

  @override
  double arrivalOf(SettingsPlace place) {
    final grid = _grid;
    if (_entrance.isCompleted || grid == null) return 1;
    final index = grid.tiles.keys.takeWhile((key) => key != place).length;
    return _TileOpacity.arrival(_rise(index).transform(_entrance.value));
  }

  @override
  void opened(SettingsPlaceRoute route) {
    _taken.parent = route.taken;
    _opened.value = route;
    _bringIntoView(route.place.value);
    void moved() => _bringIntoView(route.place.value);
    route.place.addListener(moved);
    unawaited(
      route.completed.whenComplete(() {
        if (!mounted || _route != route) return;
        _taken.parent = kAlwaysDismissedAnimation;
        _opened.value = null;
      }),
    );
  }

  /// Scrolls the tile that an open place goes back to onto the page, where
  /// the place it opened from left it out.
  void _bringIntoView(SettingsPlace place) {
    final tile = _keys[place]?.currentContext;
    if (tile == null || _onScreen(tile)) return;
    unawaited(Scrollable.ensureVisible(tile, alignment: .5));
  }

  /// Under an open place the list may have jumped without another layout.
  static bool _onScreen(BuildContext tile) {
    final box = tile.findRenderObject();
    final list = Scrollable.maybeOf(tile)?.position;
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    if (list == null || !list.hasPixels || !list.hasViewportDimension) {
      return true;
    }
    final top =
        RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset -
        list.pixels;
    return top < list.viewportDimension && top + box.size.height > 0;
  }

  void _open(SettingsPlace place, {SettingsPart? part, String? target}) {
    final previous = _route;
    PlaceReturn? resume;
    if (previous != null &&
        previous.place.value == place &&
        previous.taken.value > 0 &&
        part == null &&
        target == null) {
      resume = previous.takeReturn();
      if (resume == null) return;
    }
    unawaited(
      openSettingsPlace(
        context,
        place,
        part: part,
        target: target,
        tiles: this,
        resume: resume,
      ),
    );
  }

  Future<void> _search() async {
    if (!_inFront) return;
    await openSettingsSearch(context, from: _searchFrom, onOpen: _open);
  }

  final _photo = GlobalKey();

  ProfileRoute? _profile;
  bool get _profileOpen => _profile != null;

  void _followProfile(ProfileRoute route) {
    setState(() => _profile = route);
    void restore() {
      if (mounted && _profile == route) setState(() => _profile = null);
    }

    // The card must paint its photo in the very frame that removes the
    // overlay. Waiting for completed alone leaves the slot empty for a frame.
    route.entranceAnimation!.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && !route.isActive) restore();
    });
    // Removing a route outright can skip the closing animation.
    unawaited(route.completed.whenComplete(restore));
  }

  void _openProfile({Animation<double>? opacity}) {
    if (!_inFront) return;
    final profile = ref.read(userProfileProvider).value;
    if (profile == null) return;
    final previous = _profile;
    final resume = previous?.takeReturn();
    if (previous != null && resume == null) return;
    // As the places do.
    HapticFeedback.selectionClick();
    unawaited(
      openProfile(
        context,
        profile,
        from: _photo,
        sourceOpacity: opacity?.value == 1 ? null : opacity,
        resume: resume,
        onOpening: _followProfile,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = materialPhoneLayout(context);
    final beside = settingsPlaceBeside(context);
    final title = context.l10n.settingsTitle;
    final search = SettingsSearchButton(key: _searchFrom, onPressed: _search);
    // An upright phone has the profile over the places. A computer already
    // names it in its sidebar.
    final roomy = MediaQuery.widthOf(context) >= 600;
    final overPlaces = !isDesktopPlatform && !roomy;
    final cardFade = overPlaces
        ? _TileOpacity(
            _entrance.drive(CurveTween(curve: _rise(0))),
            _taken,
            false,
          )
        : null;
    // On low, Back can slide even if Reduce Motion cut the opening.
    // Keep both the original photo and the grid behind that slide.
    final opening = _profile?.taken;
    final growing =
        opening != kAlwaysDismissedAnimation &&
            MaterialMotionScope.of(
              context,
              MotionArea.pages,
            ).atLeast(MaterialMotionTier.mid)
        ? opening
        : null;
    final profile = isDesktopPlatform
        ? _ProfileButton(
            photo: _photo,
            hidden: growing != null,
            onPressed: _openProfile,
          )
        : SettingsProfileCard(
            photo: _photo,
            hidden: growing != null,
            small: roomy,
            onPressed: () => _openProfile(opacity: cardFade),
          );
    // The corner of the bar lies this far outside the tiles.
    final aside = placeMargin(phone: phone) - 8;
    // A computer has room for the field itself, where its open pages have it.
    final trailing = isDesktopPlatform
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SettingsSearchField(key: _searchFrom, onPressed: _search),
              const SizedBox(width: 8),
              profile,
            ],
          )
        : overPlaces
        ? search
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              search,
              const SizedBox(width: 4),
              Flexible(child: profile),
              SizedBox(width: aside),
            ],
          );
    final places = settingsPlaces(ref, watch: true);
    final page = PlaceViewer(
      key: _inside,
      // The photo moves on the profile route. Let the grid rest through
      // both transitions, including the frames before TickerMode changes.
      enabled: !_profileOpen,
      look: placeLookOf(context),
      child: CustomScrollView(
        slivers: [
          // The two bars place Search a few pixels apart. Let the first
          // leave with the tiles before the new controls become visible.
          widget.asPage
              ? AppSliverHeader.page(
                  title: title,
                  opacity: _titleOpacity,
                  ground: _titleGround,
                  actions: overPlaces || isDesktopPlatform
                      ? [search, if (!overPlaces) profile]
                      : [search, profile, SizedBox(width: aside)],
                )
              : AppSliverHeader.tabRoot(
                  title: title,
                  opacity: _titleOpacity,
                  ground: _titleGround,
                  titleTrailing: trailing,
                  titleTrailingWidth: isDesktopPlatform
                      ? SettingsSearchField.widthIn(context) + 8 + 56
                      : overPlaces
                      ? null
                      : 60 + SettingsProfileCard.cornerWidth + aside,
                ),
          if (cardFade != null)
            SliverToBoxAdapter(
              child: _OverPlaces(
                opacity: cardFade,
                margin: placeMargin(phone: phone),
                child: profile,
              ),
            ),
          SliverLayoutInfoBuilder(
            select: (constraints) => (
              width: constraints.crossAxisExtent,
              height: constraints.viewportMainAxisExtent,
              before: constraints.precedingScrollExtent,
            ),
            builder: (context, room) {
              const top = _Tiles.above;
              // A pane can grow without a scroll or a change to the phone's
              // fixed tile bounds. Let each state check its new view then.
              if (_tileViewport != room.height) {
                _tileViewport = room.height;
                _tiles.clear();
              }
              final margin = placeMargin(phone: phone);
              final grid = _grid = PlaceGrid(
                places,
                room.width - margin * 2,
                height:
                    room.height -
                    room.before -
                    MediaQuery.paddingOf(context).bottom -
                    24,
                phone: phone,
                extra: placeLabelRoom(context) - (phone ? 60 : 78),
              );
              return SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, top, margin, 12),
                sliver: SliverToBoxAdapter(
                  child: SizedBox(
                    height: grid.height,
                    // Keep the same pictures behind both halves of the
                    // profile transition, even as the route becomes opaque.
                    child: TickerMode(
                      enabled: !_profileOpen,
                      child: _Tiles(
                        root: this,
                        places: places,
                        grid: grid,
                        start: room.before + top,
                        wide: beside,
                        profile: Theme.of(context).colorScheme.surface.a == 1
                            ? growing
                            : null,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
    return ValueListenableBuilder(
      valueListenable: _covered,
      builder: (_, covered, child) =>
          TransitionTapGuard(ignoring: covered, child: child),
      child: page,
    );
  }
}

// Those further down are past the edge of the page as it opens.
double _riseStart(int index) => math.min(index, 10) * .045;

Interval _rise(int index) {
  final start = _riseStart(index);
  return Interval(start, start + .5, curve: Curves.easeOutCubic);
}

/// The tiles, which make room for the one that opens.
class _Tiles extends ConsumerWidget {
  const _Tiles({
    required this.root,
    required this.places,
    required this.grid,
    required this.start,
    required this.wide,
    required this.profile,
  });

  final _SettingsPlacesRootState root;
  final List<SettingsPlace> places;
  final PlaceGrid grid;
  final double start;
  final bool wide;
  final Animation<double>? profile;

  /// The room between the title, or the card, and the first tile.
  static const double above = 8;

  /// How far the other tiles move aside.
  static const double _aside = 46;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final facts = watchPlaceFacts(context, ref);
    // Only the transforms and opacity move during an entrance or a push.
    final tiles = [
      for (final place in places)
        root._tileFor(
          place,
          fact: facts[place]!,
          broad: grid.isBroad(place),
          wide: wide,
          bounds: grid[place]!.translate(0, start),
        ),
    ];
    // Only a different destination changes the layout of the group. The
    // entrance and the push both run on the render boxes, even if they overlap.
    return ValueListenableBuilder(
      valueListenable: root._opened,
      builder: (context, route, _) => ListenableBuilder(
        listenable: route?.place ?? kAlwaysDismissedAnimation,
        builder: (context, _) {
          final opened = route?.place.value;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (index, place) in places.indexed)
                _placed(
                  context,
                  place,
                  tiles[index],
                  index: index,
                  opened: opened,
                  opening: route?.taken ?? kAlwaysDismissedAnimation,
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _placed(
    BuildContext context,
    SettingsPlace place,
    Widget tile, {
    required int index,
    required SettingsPlace? opened,
    required Animation<double> opening,
  }) {
    final rect = grid[place]!;
    final entrance = root._entrance.isCompleted
        ? kAlwaysCompleteAnimation
        : root._entrance.drive(CurveTween(curve: _rise(index)));
    final taken = wide || place == opened;
    Animation<double> opacity = _TileOpacity(entrance, opening, taken);
    final photo = profile;
    if (photo != null) {
      opacity = AnimationMin(opacity, photo.drive(_BelowProfile(photo, index)));
    }
    Animation<Offset> shift = entrance.drive(
      Tween(begin: Offset(0, 34 / rect.height), end: Offset.zero),
    );
    if (opened != null && !taken) {
      final away = rect.center - (grid[opened] ?? rect).center;
      final side = away / math.max(1, away.distance) * _aside;
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final end = Offset(
        (rtl ? -side.dx : side.dx) / math.max(1, rect.width),
        side.dy / rect.height,
      );
      shift = _TileShift(
        shift,
        opening.drive(Tween(begin: Offset.zero, end: end)),
      );
    }
    Widget face = FadeTransition(
      opacity: opacity,
      child: _InTurn(
        index: index,
        built: root._built,
        anchor: root._keys[place]!,
        child: tile,
      ),
    );
    if (place == SettingsPlace.appearance) {
      // The button stays in the grid while the page takes the picture.
      // Let it shrink into its corner as the cutout closes.
      final scale = taken
          ? opening.drive(const _ButtonScale())
          : kAlwaysCompleteAnimation;
      face = Stack(
        fit: StackFit.expand,
        children: [
          face,
          PositionedDirectional(
            end: 0,
            bottom: 0,
            child: FadeTransition(
              opacity: taken && opened != null
                  ? AnimationMin(_TileOpacity(entrance, opening, false), scale)
                  : opacity,
              child: ScaleTransition(
                scale: scale,
                alignment: AlignmentDirectional.bottomEnd.resolve(
                  Directionality.of(context),
                ),
                child: const _DayAndNight(),
              ),
            ),
          ),
        ],
      );
    }
    return PositionedDirectional(
      key: ValueKey(place),
      start: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      child: RepaintingSlideTransition(position: shift, child: face),
    );
  }
}

class _TitleGround extends Animatable<double> {
  const _TitleGround();

  @override
  double transform(double t) =>
      (1 - t * _Tiles._aside / _Tiles.above).clamp(0.0, 1.0);
}

class _ButtonScale extends Animatable<double> {
  const _ButtonScale();

  @override
  double transform(double t) => PlaceTilePainter.buttonScale(t);
}

class _TileOpacity extends CompoundAnimation<double> {
  _TileOpacity(Animation<double> arrival, Animation<double> opening, this.taken)
    : super(first: arrival, next: opening);

  final bool taken;

  static double arrival(double t) => (t * 1.6).clamp(0.0, 1.0);

  @override
  double get value {
    final open = next.value;
    if (taken && open > 0) return 0;
    return arrival(first.value) * (1 - open * 1.7).clamp(0.0, 1.0);
  }
}

class _TileShift extends CompoundAnimation<Offset> {
  _TileShift(Animation<Offset> arrival, Animation<Offset> opening)
    : super(first: arrival, next: opening);

  @override
  Offset get value => first.value + next.value;
}

// A cold grid can take several frames to rasterize at once. On the way
// back, bring its pictures in a few at a time behind the opaque surface.
// The foreground supplies the fade. Every tile must be there as soon as
// that surface turns translucent, even on an interrupted swipe.
class _BelowProfile extends Animatable<double> {
  const _BelowProfile(this.opening, this.index);

  final Animation<double> opening;
  final int index;

  @override
  double transform(double t) {
    const bands = 7;
    const covered = ProfileRoute.coveredAt;
    if (t < covered) return 1;
    if (opening.status != AnimationStatus.reverse) return 0;
    final step = (index % bands + 1) / bands;
    return t < 1 - (1 - covered) * step ? 1 : 0;
  }
}

/// Leaves the room of a tile empty until its turn to be [built].
class _InTurn extends StatefulWidget {
  const _InTurn({
    required this.index,
    required this.built,
    required this.anchor,
    required this.child,
  });

  final int index;
  final ValueListenable<int> built;

  /// Marks the room for a place that opens before its tile is built.
  final GlobalKey anchor;
  final Widget child;

  @override
  State<_InTurn> createState() => _InTurnState();
}

class _InTurnState extends State<_InTurn> {
  late bool _due = widget.built.value > widget.index;

  @override
  void initState() {
    super.initState();
    if (!_due) widget.built.addListener(_check);
  }

  void _check() {
    if (widget.built.value <= widget.index) return;
    widget.built.removeListener(_check);
    setState(() => _due = true);
  }

  @override
  void dispose() {
    widget.built.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _due ? widget.child : SizedBox.expand(key: widget.anchor);
}

class _Tile extends ConsumerStatefulWidget {
  const _Tile({
    required this.anchor,
    required this.place,
    required this.fact,
    required this.broad,
    required this.wide,
    required this.bounds,
    required this.onTap,
  });

  final GlobalKey anchor;
  final SettingsPlace place;
  final String fact;
  final bool broad;
  final bool wide;
  final Rect bounds;
  final VoidCallback onTap;

  @override
  ConsumerState<_Tile> createState() => _TileState();
}

class _TileState extends ConsumerState<_Tile>
    with SingleTickerProviderStateMixin {
  /// A pointer over the tile rounds it and brings its picture nearer.
  late final _hover = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );

  /// The list the tile is in, and whether it is near enough to be seen.
  ScrollPosition? _list;
  bool _seen = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final list = Scrollable.maybeOf(context)?.position;
    if (list != _list) {
      _list?.removeListener(_look);
      _list = list?..addListener(_look);
    }
    _seen = _nearby;
    if (MaterialMotionScope.reduced(context) && !_hover.isDismissed) {
      _hover.value = 0;
    }
  }

  @override
  void didUpdateWidget(_Tile oldWidget) {
    super.didUpdateWidget(oldWidget);
    _seen = _nearby;
  }

  /// The grid already knows the tile's range in the list. No walk up the
  /// render tree per tile on every scroll. Keep a little room for a fling.
  bool get _nearby {
    final list = _list;
    if (list == null || !list.hasPixels || !list.hasViewportDimension) {
      return true;
    }
    return widget.bounds.top < list.pixels + list.viewportDimension + 260 &&
        widget.bounds.bottom > list.pixels - 260;
  }

  void _look() {
    final seen = _nearby;
    if (seen != _seen) setState(() => _seen = seen);
  }

  void _hovered(bool on) {
    if (MaterialMotionScope.reduced(context)) return;
    if (on) ref.read(placeMotionProvider).wake();
    unawaited(_hover.animateTo(on ? 1 : 0, curve: Curves.easeOutCubic));
  }

  @override
  void dispose() {
    _list?.removeListener(_look);
    _hover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.place.title(context.l10n);
    return Semantics(
      button: true,
      label: widget.fact.isEmpty ? title : '$title, ${widget.fact}',
      excludeSemantics: true,
      onTap: widget.onTap,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: _hovered,
        onShowFocusHighlight: _hovered,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap(),
          ),
        },
        child: ExpressivePressable.tracking(
          // The growing page takes over the release. A separate tap
          // bounce would pull it back into the grid as it opens.
          tapBounce: false,
          child: GestureDetector(
            key: widget.anchor,
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedBuilder(
              animation: _hover,
              builder: (context, _) => PlaceTileBox(
                motion: ref.read(placeMotionProvider),
                place: widget.place,
                part: widget.place.parts.first,
                pose: PlaceTilePose(
                  hover: _hover.value,
                  labelRoom: placeLabelRoom(context),
                ),
                title: title,
                fact: widget.fact,
                broad: widget.broad,
                wide: widget.wide,
                seen: _seen,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The round button in the corner of Appearance: day to night and back.
class _DayAndNight extends ConsumerWidget {
  const _DayAndNight();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration(milliseconds: 400), Curves.easeOutBack),
    );
    return Tooltip(
      message: dark
          ? context.l10n.settingsUseLight
          : context.l10n.settingsUseDark,
      child: ExpressivePressable(
        color: scheme.primary,
        shape: const CircleBorder(),
        onTap: () {
          if (!TickerMode.getValuesNotifier(context).value.enabled) return;
          HapticFeedback.selectionClick();
          final box = context.findRenderObject()! as RenderBox;
          ThemeReveal.from(
            context,
            box.localToGlobal(box.size.center(Offset.zero)),
          );
          unawaited(
            ref
                .read(themeProvider.notifier)
                .setThemeMode(dark ? ThemeMode.light : ThemeMode.dark),
          );
        },
        child: SizedBox.square(
          dimension: PlaceTilePainter.buttonRadius * 2,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: dark ? 1 : 0),
            duration: motion.duration,
            curve: motion.curve,
            builder: (context, sun, _) => Stack(
              alignment: Alignment.center,
              children: [
                for (final (icon, shown, turn) in [
                  (Icons.light_mode_outlined, sun, (1 - sun) * 2),
                  (Icons.dark_mode_outlined, 1 - sun, -sun * 2),
                ])
                  if (shown > .02)
                    Transform.rotate(
                      angle: turn,
                      child: Transform.scale(
                        scale: shown.clamp(0.0, 1.2),
                        child: AppIcon(icon, size: 25, color: scheme.onPrimary),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The card above the tiles, which comes and goes with them.
class _OverPlaces extends StatelessWidget {
  const _OverPlaces({
    required this.opacity,
    required this.margin,
    required this.child,
  });

  final _TileOpacity opacity;
  final double margin;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RepaintingTranslation(
      distance: _ProfileShift(opacity.first, opacity.next),
      child: FadeTransition(
        opacity: opacity,
        child: Padding(
          padding: EdgeInsets.fromLTRB(margin, _Tiles.above, margin, 0),
          child: child,
        ),
      ),
    );
  }
}

class _ProfileShift extends CompoundAnimation<double> {
  _ProfileShift(Animation<double> arrival, Animation<double> opening)
    : super(first: arrival, next: opening);

  @override
  double get value => (1 - first.value) * 34 - _Tiles._aside * next.value;
}

/// The listener's picture, which opens the profile.
class _ProfileButton extends ConsumerWidget {
  const _ProfileButton({
    required this.photo,
    required this.hidden,
    required this.onPressed,
  });

  final GlobalKey photo;

  /// Whether the open profile has the photo.
  final bool hidden;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider).value;
    return IconButton(
      tooltip: context.l10n.profileTitle,
      iconSize: settingsPhotoSize,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
      visualDensity: VisualDensity.standard,
      onPressed: profile == null ? null : onPressed,
      icon: Opacity(
        key: photo,
        opacity: hidden ? 0 : 1,
        child: ProfileAvatar(
          name: profile?.name ?? ref.watch(userProfileNameProvider),
          photoPath: profile?.photoPath,
          shape: profile?.shape,
          size: settingsPhotoSize,
        ),
      ),
    );
  }
}
