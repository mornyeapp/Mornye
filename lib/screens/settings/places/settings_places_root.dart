import 'dart:async';
import 'dart:math' as math;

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
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/theme_reveal.dart';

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

  /// The tiles coming in when Settings opens.
  late final _entrance = AnimationController(
    vsync: this,
    duration: MotionPace.duration(const Duration(milliseconds: 1000)),
  );
  Timer? _measuring;
  SettingsPlaceRoute? _route;
  PlaceGrid? _grid;

  /// The button or field that the search grows out of.
  final _searchFrom = GlobalKey();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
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
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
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
    super.dispose();
  }

  /// Whether this page is the one in front.
  bool get _inFront =>
      mounted &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.of(context)?.isCurrent ?? false);

  bool _pageSearch() {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return false;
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
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: within) & box.size;
  }

  @override
  bool isBroad(SettingsPlace place) => _grid?.isBroad(place) ?? place.leads;

  @override
  void opened(SettingsPlaceRoute route) {
    setState(() => _route = route);
    _bringIntoView(route.place.value);
    void moved() => _bringIntoView(route.place.value);
    route.place.addListener(moved);
    unawaited(
      route.completed.whenComplete(() {
        if (mounted && _route == route) setState(() => _route = null);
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

  void _open(SettingsPlace place, {SettingsPart? part, String? target}) =>
      unawaited(
        openSettingsPlace(
          context,
          place,
          part: part,
          target: target,
          tiles: this,
        ),
      );

  Future<void> _search() =>
      openSettingsSearch(context, from: _searchFrom, onOpen: _open);

  final _photo = GlobalKey();

  /// Whether the profile is open, which has the small photo then.
  Animation<double>? _profileOpening;
  bool get _profileOpen => _profileOpening != null;

  /// A profile that slides in brings a photo of its own.
  bool get _photoTaken =>
      _profileOpen && _profileOpening != kAlwaysDismissedAnimation;

  void _openProfile() {
    final profile = ref.read(userProfileProvider).value;
    if (profile == null || _profileOpen) return;
    unawaited(
      openProfile(
        context,
        profile,
        from: _photo,
        onOpening: (opening) => setState(() => _profileOpening = opening),
      ).whenComplete(() {
        if (mounted) setState(() => _profileOpening = null);
      }),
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
    final profile = isDesktopPlatform
        ? _ProfileButton(
            photo: _photo,
            hidden: _photoTaken,
            onPressed: _openProfile,
          )
        : SettingsProfileCard(
            photo: _photo,
            hidden: _photoTaken,
            small: roomy,
            onPressed: _openProfile,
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
    return PlaceViewer(
      // The photo moves on the profile route. Let the grid rest through
      // both transitions, including the frames before TickerMode changes.
      enabled: !_profileOpen,
      look: placeLookOf(context),
      child: CustomScrollView(
        slivers: [
          if (widget.asPage)
            AppSliverHeader.page(
              title: title,
              actions: overPlaces || isDesktopPlatform
                  ? [search, if (!overPlaces) profile]
                  : [search, profile, SizedBox(width: aside)],
            )
          else
            AppSliverHeader.tabRoot(
              title: title,
              titleTrailing: trailing,
              titleTrailingWidth: isDesktopPlatform
                  ? SettingsSearchField.widthIn(context) + 8 + 56
                  : overPlaces
                  ? null
                  : 60 + SettingsProfileCard.cornerWidth + aside,
            ),
          if (overPlaces)
            SliverToBoxAdapter(
              child: _OverPlaces(
                entrance: _entrance,
                opening: _route?.taken ?? kAlwaysDismissedAnimation,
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
              const top = 8.0;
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
                            ? _profileOpening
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
  }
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

  /// How far the other tiles move aside.
  static const double _aside = 46;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final facts = watchPlaceFacts(context, ref);
    final route = root._route;
    final opening = route?.taken ?? kAlwaysDismissedAnimation;
    // Only the transforms and opacity move during an entrance or a push.
    final tiles = [
      for (final place in places)
        _Tile(
          place: place,
          fact: facts[place]!,
          broad: grid.isBroad(place),
          wide: wide,
          bounds: grid[place]!.translate(0, start),
          onTap: () {
            HapticFeedback.selectionClick();
            root._open(place);
          },
        ),
    ];
    return AnimatedBuilder(
      animation: Listenable.merge([opening, root._entrance, ?route?.place]),
      builder: (context, _) {
        final open = opening.value;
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
                open: open,
              ),
          ],
        );
      },
    );
  }

  Widget _placed(
    BuildContext context,
    SettingsPlace place,
    Widget tile, {
    required int index,
    required SettingsPlace? opened,
    required double open,
  }) {
    final rect = grid[place]!;
    var opacity = 1.0;
    var shift = Offset.zero;
    if (opened != null && open > 0) {
      if (wide || place == opened) {
        // The open page draws it from here on.
        opacity = 0;
      } else {
        opacity = (1 - open * 1.7).clamp(0.0, 1.0);
        final away = rect.center - (grid[opened] ?? rect).center;
        shift = away / math.max(1, away.distance) * _aside * open;
      }
    }
    // Those further down are past the edge of the page as it opens.
    final age = root._entrance.value - math.min(index, 10) * .045;
    if (root._entrance.value < 1) {
      final along = Curves.easeOutCubic.transform((age / .5).clamp(0.0, 1.0));
      opacity *= (along * 1.6).clamp(0.0, 1.0);
      shift += Offset(0, (1 - along) * 34);
    }
    if (Directionality.of(context) == TextDirection.rtl) {
      shift = Offset(-shift.dx, shift.dy);
    }
    return PositionedDirectional(
      key: ValueKey(place),
      start: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      child: SizedBox(
        key: root._keys[place],
        child: Transform.translate(
          offset: shift,
          child: FadeTransition(
            opacity: _tileOpacity(index, opacity),
            child: tile,
          ),
        ),
      ),
    );
  }

  Animation<double> _tileOpacity(int index, double opacity) {
    final opening = profile;
    if (opening == null) {
      return opacity == 1
          ? kAlwaysCompleteAnimation
          : AlwaysStoppedAnimation(opacity);
    }
    return opening.drive(_BelowProfile(opening, index, opacity));
  }
}

// A cold grid can take several frames to rasterize at once. On the way
// back, bring its pictures in a few at a time behind the opaque surface.
// The foreground supplies the fade. Every tile must be there as soon as
// that surface turns translucent, even on an interrupted swipe.
class _BelowProfile extends Animatable<double> {
  const _BelowProfile(this.opening, this.index, this.opacity);

  final Animation<double> opening;
  final int index;
  final double opacity;

  @override
  double transform(double t) {
    const bands = 7;
    const covered = ProfileRoute.coveredAt;
    if (t < covered) return opacity;
    if (opening.status != AnimationStatus.reverse) return 0;
    final step = (index % bands + 1) / bands;
    return t < 1 - (1 - covered) * step ? opacity : 0;
  }
}

class _Tile extends ConsumerStatefulWidget {
  const _Tile({
    required this.place,
    required this.fact,
    required this.broad,
    required this.wide,
    required this.bounds,
    required this.onTap,
  });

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
    if (MediaQuery.disableAnimationsOf(context)) return;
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
    final appearance = widget.place == SettingsPlace.appearance;
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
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
              child: GestureDetector(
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
        ),
        if (appearance)
          const PositionedDirectional(end: 0, bottom: 0, child: _DayAndNight()),
      ],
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
    required this.entrance,
    required this.opening,
    required this.margin,
    required this.child,
  });

  final Animation<double> entrance, opening;
  final double margin;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([entrance, opening]),
    builder: (context, child) {
      final come = Curves.easeOutCubic.transform(
        (entrance.value / .5).clamp(0.0, 1.0),
      );
      final open = opening.value;
      return Transform.translate(
        offset: Offset(0, (1 - come) * 34 - _Tiles._aside * open),
        child: Opacity(
          opacity: ((come * 1.6).clamp(0.0, 1.0) * (1 - open * 1.7)).clamp(
            0.0,
            1.0,
          ),
          child: child,
        ),
      );
    },
    child: Padding(
      padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
      child: child,
    ),
  );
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
