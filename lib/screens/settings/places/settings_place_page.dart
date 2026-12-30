import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/link_pairing/desk/desk_pairing_route.dart';
import 'package:mornye/screens/settings/desk/desk_device_permissions.dart';
import 'package:mornye/screens/settings/places/place_facts.dart';
import 'package:mornye/screens/settings/places/place_geometry.dart';
import 'package:mornye/screens/settings/places/place_keys.dart';
import 'package:mornye/screens/settings/places/place_motion.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/place_pull.dart';
import 'package:mornye/screens/settings/places/place_tabs.dart';
import 'package:mornye/screens/settings/places/place_tile.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_aside.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/screens/settings/places/settings_place_search.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/link/desk/desk_devices_picture.dart';
import 'package:mornye/widgets/motion/grown_page_route.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:mornye/widgets/transition_tap_guard.dart';

part 'settings_place_upright.dart';
part 'settings_place_beside.dart';
part 'settings_place_over.dart';

/// An open place of Settings: the picture of the part in view, the parts to
/// choose from and their options.
class SettingsPlacePage extends ConsumerStatefulWidget {
  const SettingsPlacePage({super.key, required this.route});

  final SettingsPlaceRoute route;

  @override
  ConsumerState<SettingsPlacePage> createState() => _SettingsPlacePageState();
}

class _SettingsPlacePageState extends ConsumerState<SettingsPlacePage>
    with TickerProviderStateMixin, _PlaceAside {
  SettingsPlaceRoute get _route => widget.route;
  Animation<double> get _opening => _route.opening;

  late final _barFade = _ControlFade(_opening.drive(_nameRamp));
  late final _rowFade = _ControlFade(_opening.drive(_rowsRamp));
  final _rowsReady = ValueNotifier(false);

  /// The groups of rows an upright page has laid out, null once it has all.
  final _groups = ValueNotifier<int?>(0);
  late final _switchFade = _ControlFade(
    _opening.drive(const OpeningRamp(.6, 1)),
  );

  late SettingsPlace _place = _route.place.value;
  late SettingsPart _part =
      _route.part ?? _route.resume?.part ?? _place.parts.first;
  late String? _target = _route.target;

  /// Whether the style went to one without places, and the page with it.
  bool _left = false;

  /// The part an upright page lists: the one before while its rows leave.
  late SettingsPart _listed = _part;

  /// Counts the lists shown, so a new one starts with rows of its own.
  int _list = 0;

  late final _scroll = ScrollController(
    initialScrollOffset: _route.resume?.scroll ?? 0,
  );
  late final _pull = PlacePull(_route);

  /// The seconds since the rows came in.
  late final _entrance = AnimationController(
    vsync: SteadyStartTicks(this, smoothGaps: true),
    upperBound: SettingsRowEntrance.seconds,
    duration: const Duration(milliseconds: 900),
  );

  /// The old rows leaving, before the new ones come in.
  late final _shown = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 90),
  );

  /// One part's picture taking the place of another's.
  late final _changing = AnimationController(
    vsync: SteadyStartTicks(this, smoothGaps: true),
    value: 1,
    duration: const Duration(milliseconds: 260),
  );
  PartChange? _change;

  /// One place taking the place of another beside the navigation.
  late final _switching = AnimationController.unbounded(
    vsync: SteadyStartTicks(this, smoothGaps: true),
    value: 1,
  );
  final _shareFrom = <SettingsPlace, double>{};

  /// How far a finger holds the picture to the side.
  final _drag = ValueNotifier<double>(0);
  double? _swipe;
  late final AnimationController _dragBack = AnimationController.unbounded(
    vsync: this,
  )..addListener(() => _drag.value = _dragBack.value);

  // Beside the navigation, the part a tab or a touch chose keeps its picture
  // until the list moves on.
  final _headings = <SettingsPart, GlobalKey>{};
  List<SettingsPart> _visibleParts = const [];
  bool? _beside;
  double? _heldAt;
  Future<void>? _leading;

  /// The button or field that the search grows out of.
  final _searchFrom = GlobalKey();

  bool get _still => !MaterialMotionScope.allows(
    context,
    MaterialMotionTier.mid,
    MotionArea.pages,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Switching to the side by side layout removes the gesture detectors.
    // The scroll view it replaces won't send an end notification.
    final beside = settingsPlaceBeside(context);
    if (_beside != null && _beside != beside) {
      _heldAt = null;
      _leading = null;
      _settleRows();
      if (beside) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _beside != true || _target != null) return;
          _leadTo(_part, jump: true);
        });
      }
    }
    _beside = beside;
    if (beside) {
      if (_pull.isActive) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _pull.release(null);
        });
      }
      if (_swipe != null) {
        _swipe = null;
        _dragBack.value = 0;
      }
    }
    if (!_still) return;
    if (!_entrance.isCompleted) _entrance.value = _entrance.upperBound;
    if (_changing.isAnimating) _changing.value = 1;
    if (_switching.isAnimating) _switching.value = 1;
    if (_dragBack.isAnimating) _dragBack.value = 0;
    if (_shown.isAnimating) _shown.value = _listed == _part ? 1 : 0;
    if (_leading case final leading?) _finishLeading(leading);
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_followList);
    HardwareKeyboard.instance.addHandler(_onKey);
    _route.onSearch = _search;
    _route.currentView = () => (
      scroll: math.max(0.0, _scroll.positions.singleOrNull?.pixels ?? 0),
      part: _part,
    );
    _opening.addListener(_prepareRows);
    _prepareRows();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _enterRows(delay: _opening.isCompleted ? 0 : .12);
      if (_route.part case final part? when settingsPlaceBeside(context)) {
        if (_target == null) _leadTo(part, jump: true);
        _heldAt = double.infinity;
      }
    });
  }

  // Give the tile its first motion before laying out an invisible list.
  // The rows only start fading in at .5, so each frame before takes one more
  // group. Do this once: a closing drag can reverse all the way back without
  // losing the controls or their state.
  void _prepareRows() {
    final open = _opening.value;
    // A resumed, scrolled head needs its full extent on the first frame.
    final paced =
        _route.tiles != null &&
        _target == null &&
        (_route.resume?.scroll ?? 0) == 0;
    if (paced && open < .04) return;
    _rowsReady.value = true;
    if (paced && open < .4) {
      _groups.value = _groups.value! + 1;
      return;
    }
    _opening.removeListener(_prepareRows);
    _groups.value = null;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _route.onSearch = null;
    _route.currentView = null;
    _opening.removeListener(_prepareRows);
    _rowsReady.dispose();
    _groups.dispose();
    _barFade.dispose();
    _rowFade.dispose();
    _switchFade.dispose();
    _scroll.dispose();
    _entrance.dispose();
    _shown.dispose();
    _changing.dispose();
    _switching.dispose();
    _dragBack.dispose();
    _drag.dispose();
    _disposeAside();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted || !_route.isCurrent) return false;
    // A nested navigator can keep this route current on a parked tab.
    if (!TickerMode.getValuesNotifier(context).value.enabled) return false;
    if (!settingsPlaceBeside(context)) return false;
    final place = placeForKey(event, settingsPlaces(ref));
    if (place == null) return false;
    _openPlace(place);
    return true;
  }

  void _enterRows({double delay = 0}) {
    if (_still) {
      if (!_entrance.isCompleted) _entrance.value = _entrance.upperBound;
      return;
    }
    // Rows of a page that still grows wait for the room to be theirs.
    _entrance.duration = MotionPace.duration(
      Duration(milliseconds: 900 + (delay * 1000).round()),
    );
    unawaited(
      _entrance.animateTo(
        _entrance.upperBound,
        curve: Interval(delay / (.9 + delay), 1),
      ),
    );
  }

  /// Shows the picture of [part] in place of the one before it.
  void _setPart(SettingsPart part, {double? swipe}) {
    if (part == _part) return;
    final parts = _place.parts;
    // Capture the visible pictures before resetting the shared clock.
    // Each change also owns the callbacks that show the corresponding rows.
    final step = (parts.indexOf(part) - parts.indexOf(_part)).sign;
    final rtl =
        _beside != true && Directionality.of(context) == TextDirection.rtl;
    final change = PartChange(
      _part,
      part,
      rtl ? -step : step,
      _changing.view,
      interrupted: _changing.isAnimating ? _change : null,
      drag: swipe ?? 0,
    );
    // The outgoing pictures now carry the drag. A new one comes in from
    // its own side, independent of how far the finger travelled.
    if (swipe != null) _dragBack.value = 0;
    _change = change;
    setState(() => _part = part);
    if (_still) {
      _changing.value = 1;
    } else {
      _changing.duration = MotionPace.duration(
        const Duration(milliseconds: 260) * change.remaining,
      );
      unawaited(_changing.forward(from: 0));
    }
    ref.read(placeMotionProvider).wake(changed: true);
  }

  // The layout or available parts can change while the old rows fade or
  // before the new rows start rising. Neither callback owns the list then.
  void _settleRows() {
    _listed = _part;
    if (!_shown.isCompleted) _shown.value = 1;
    if (_change != null && _entrance.isDismissed) {
      _entrance.value = _entrance.upperBound;
    }
  }

  /// Opens [part] alone, as an upright page shows it.
  Future<void> _openPart(
    SettingsPart part, {
    double? swipe,
    String? target,
  }) async {
    if (part == _part) return;
    _setPart(part, swipe: swipe);
    final change = _change;
    if (_listed == part && target == null) {
      // The requested rows are still on screen. Let their fade turn back
      // without losing the scroll position or replaying their entrance.
      if (_still) {
        _shown.value = 1;
      } else {
        unawaited(_shown.forward());
        if (_entrance.isDismissed) _enterRows();
      }
      return;
    }
    if (!_still) {
      _shown.duration = MotionPace.duration(const Duration(milliseconds: 90));
      await _shown.reverse().orCancel.catchError((_) {});
      if (!mounted || _change != change || _beside == true) return;
    }
    // The head stays as small as it is, and grows back with the new rows.
    final kept = math.min(
      _scroll.hasClients ? _scroll.offset : 0.0,
      _headTravel,
    );
    setState(() {
      _list++;
      _listed = part;
      _target = target;
    });
    _shown.value = 1;
    _entrance.value = _still ? _entrance.upperBound : 0;
    if (_scroll.hasClients && _scroll.offset != kept) _scroll.jumpTo(kept);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _change != change || _beside == true) return;
      _enterRows();
      if (kept > 0 && target == null && _scroll.hasClients) _scrollTo(0);
    });
  }

  double get _headTravel =>
      PlaceHead(top: 0, phone: materialPhoneLayout(context)).travel;

  void _scrollTo(double offset) {
    final motion = AppMotion.surface(context);
    if (_still || motion.duration == Duration.zero) {
      _scroll.jumpTo(offset);
    } else {
      unawaited(
        _scroll.animateTo(
          offset,
          duration: motion.duration,
          curve: motion.curve,
        ),
      );
    }
  }

  void _cancelSwipe() {
    if (_swipe == null) return;
    _swipe = null;
    _settleDrag(_drag.value);
  }

  void _settleDrag(double from) {
    _dragBack.value = from;
    if (_still) {
      _dragBack.value = 0;
      return;
    }
    unawaited(
      _dragBack.animateWith(
        SpringSimulation(
          MotionPace.spring(
            SpringDescription.withDampingRatio(
              mass: 1,
              stiffness: 190,
              ratio: .8,
            ),
          ),
          from,
          0,
          0,
          snapToEnd: true,
        ),
      ),
    );
  }

  // Beside the navigation: one list of every part.

  double _shareOf(SettingsPlace place) {
    final to = place == _place ? 1.0 : 0.0;
    final from = _shareFrom[place] ?? to;
    return from + (to - from) * _switching.value;
  }

  /// Another place takes the picture's room, and this one becomes a button.
  void _openPlace(SettingsPlace place, {SettingsPart? part, String? target}) {
    if (place == _place && target == null && part == null) return;
    _closeAside();
    if (place == _place) {
      final beside = settingsPlaceBeside(context);
      if (!beside && part != null && part != _part) {
        unawaited(_openPart(part, target: target));
        return;
      }
      setState(() {
        _target = target;
        if (target != null) _list++;
      });
      if (!beside || part == null) return;
      if (target == null) return _leadTo(part);
      _setPart(part);
      _heldAt = double.infinity;
      return;
    }
    for (final place in SettingsPlace.values) {
      _shareFrom[place] = _shareOf(place);
    }
    setState(() {
      _place = _route.place.value = place;
      _part = part ?? _partsOf(place).first;
      _listed = _part;
      _change = null;
      _changing.value = 1;
      _target = target;
      _list++;
      _heldAt = target == null ? null : double.infinity;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _entrance.value = 0;
    _enterRows();
    if (_still) {
      _switching.value = 1;
    } else {
      unawaited(
        _switching.animateWith(
          SpringSimulation(
            MotionPace.spring(
              SpringDescription.withDampingRatio(
                mass: 1,
                stiffness: 150,
                ratio: .84,
              ),
            ),
            0,
            1,
            0,
            snapToEnd: true,
          ),
        ),
      );
    }
    ref.read(placeMotionProvider).wake(changed: true);
  }

  /// Where [part] starts in the list, or null before it is laid out.
  double? _startOf(SettingsPart part) {
    final box = _headings[part]?.currentContext?.findRenderObject();
    return box is RenderSliver ? box.constraints.precedingScrollExtent : null;
  }

  // Use the parts already resolved by build. Reading the settings provider
  // once per heading on every scroll update also allocated a list each time.
  double get _beforeParts => _startOf(_visibleParts.first) ?? 0;

  SettingsPart? _partAt(double line) {
    if (_visibleParts.firstOrNull?.place != _place) return null;
    line += _beforeParts;
    for (var i = _visibleParts.length - 1; i >= 0; i--) {
      final part = _visibleParts[i];
      if ((_startOf(part) ?? double.infinity) <= line) return part;
    }
    return null;
  }

  void _leadTo(SettingsPart part, {bool jump = false}) {
    _setPart(part);
    if (!_scroll.hasClients) return;
    final start = _startOf(part);
    if (start == null) return;
    final offset = (start - _beforeParts).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    _heldAt = offset;
    final motion = AppMotion.surface(context);
    if (jump || _still || motion.duration == Duration.zero) {
      _leading = null;
      _scroll.jumpTo(offset);
      return;
    }
    final leading = _scroll.animateTo(
      offset,
      duration: motion.duration,
      curve: motion.curve,
    );
    _leading = leading;
    unawaited(
      leading.whenComplete(() {
        if (_leading == leading) _leading = null;
      }),
    );
  }

  // Recheck the heading after layout. Only finish the tab's own scroll,
  // never a drag or a newer selection that took its place.
  void _finishLeading(Future<void> leading) {
    final position = _scroll.positions.singleOrNull;
    if (position == null) return;
    final part = _part;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _leading != leading ||
          _part != part ||
          _beside != true ||
          _scroll.positions.singleOrNull != position ||
          !position.isScrollingNotifier.value ||
          position.userScrollDirection != ScrollDirection.idle ||
          !_still) {
        return;
      }
      _leadTo(part, jump: true);
    });
  }

  /// The picture follows the part that the list has come to.
  void _followList() {
    if (_beside != true || _leading != null || !_scroll.hasClients) {
      return;
    }
    final position = _scroll.position;
    if (!position.hasContentDimensions || position.maxScrollExtent < 4) return;
    final held = _heldAt;
    if (held != null) {
      if (held == double.infinity) {
        _heldAt = position.pixels;
        return;
      }
      if ((position.pixels - held).abs() <= 6) return;
      _heldAt = null;
    }
    // The line that decides moves down the page with the list, so the last
    // part has its turn at the end of a short one.
    final along = (position.pixels / position.maxScrollExtent).clamp(0.0, 1.0);
    final line =
        position.pixels + 40 + (position.viewportDimension * .7 - 40) * along;
    final found = _partAt(line);
    if (found != null) _setPart(found);
  }

  /// A touch on an option shows the picture of its part.
  void _touched(double y) {
    if (!_scroll.hasClients) return;
    _leading = null;
    final found = _partAt(y + _scroll.offset);
    if (found == null) return;
    _setPart(found);
    _heldAt = _scroll.offset;
  }

  Future<void> _search() => openSettingsSearch(
    context,
    from: _searchFrom,
    onOpen: (place, {part, target}) {
      if (!settingsPlaceBeside(context) && place != _place) {
        // An upright place belongs to its tile, so another one opens anew.
        unawaited(
          openSettingsPlace(
            context,
            place,
            part: part,
            target: target,
            tiles: _route.tiles,
            instead: true,
          ),
        );
        return;
      }
      _openPlace(place, part: part, target: target);
    },
  );

  bool _isBroad(SettingsPlace place) =>
      _route.tiles?.isBroad(place) ?? place.leads;

  /// The parts [place] has; one with nothing left to set stays as it was
  /// until it is closed.
  List<SettingsPart> _partsOf(SettingsPlace place, {bool watch = false}) {
    final parts = settingsPlaceParts(ref, place, watch: watch);
    return parts.isEmpty ? place.parts : parts;
  }

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) {
      if (!_left) leaveSettingsPlaces(_route, part: _part);
      _left = true;
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }
    _left = false;
    final beside = settingsPlaceBeside(context);
    final places = settingsPlaces(ref, watch: true);
    final parts = _partsOf(_place, watch: true);
    _visibleParts = parts;
    final facts = watchPlaceFacts(context, ref);
    // A part can go with the player that has it.
    if (!parts.contains(_part)) {
      _part = parts.first;
      _settleRows();
      _change = null;
    }
    final page = PlaceViewer(
      look: placeLookOf(context),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: statusIconsOver(Theme.of(context).colorScheme.surface),
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: FadeTransition(
                  opacity: _opening.drive(const OpeningRamp(.15, .75)),
                  child: ColoredBox(
                    color: Theme.of(context).colorScheme.surface,
                  ),
                ),
              ),
              beside
                  ? _PlaceBeside(
                      page: this,
                      places: places,
                      parts: parts,
                      facts: facts,
                    )
                  : Listener(
                      onPointerCancel: (_) {
                        _pull.release(null);
                        _cancelSwipe();
                      },
                      child: _PlaceUpright(
                        page: this,
                        parts: parts,
                        facts: facts,
                      ),
                    ),
              if (defaultTargetPlatform != TargetPlatform.android)
                GrownPageEdgeBack(route: _route),
            ],
          ),
        ),
      ),
    );
    if (!isDesktopPlatform) return page;
    return PopScope(
      canPop: !_asideOpen,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _closeAside();
      },
      child: SettingsPlaceAside(
        open: _openAside,
        close: _closeAside,
        child: page,
      ),
    );
  }

  /// The options of [part], as the slivers of a place.
  Widget _partSliver(SettingsPart part) => SettingsPartScope(
    entrance: _entrance,
    named: part.title(context.l10n),
    groups: _beside == true ? null : _groups,
    child: MornyeSettingsTheme(
      child: PageColumn(active: true, child: settingsPartSliver(part)),
    ),
  );

  /// [child] with the row a search leads to marked.
  Widget _marked(Widget child) => _target == null
      ? child
      : SettingsSearchHighlightScope(targetLabel: _target!, child: child);
}

/// Where the opening shows the options and what belongs to them.
const _rowsRamp = OpeningRamp(SettingsPlaceRoute.coveredAt, .95);

/// The place's name under or beside its picture.
const _nameRamp = OpeningRamp(.46, .85);

/// Ends [child] at the keyboard, so that a field in it scrolls into view.
/// The page has no scaffold that would do this.
class _AboveKeyboard extends StatelessWidget {
  const _AboveKeyboard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: child,
  );
}

/// Only the first and last visible frames change which controls can be
/// reached. Keep the contents built while their opacity follows the page.
class _ControlFade extends ValueNotifier<bool> {
  _ControlFade(this.opacity) : super(opacity.value > 0) {
    opacity.addListener(_sync);
  }

  final Animation<double> opacity;

  void _sync() => value = opacity.value > 0;

  @override
  void dispose() {
    opacity.removeListener(_sync);
    super.dispose();
  }

  Widget fade({required Widget child}) => controls(
    child: FadeTransition(opacity: opacity, child: child),
  );

  Widget controls({
    required Widget child,
    bool sliver = false,
    bool current = true,
  }) => ValueListenableBuilder(
    valueListenable: this,
    child: child,
    builder: (context, visible, child) {
      final hidden = !visible || !current;
      return ExcludeFocus(
        excluding: hidden,
        child: sliver
            ? SliverTransitionTapGuard(ignoring: hidden, sliver: child)
            : TransitionTapGuard(ignoring: hidden, child: child),
      );
    },
  );
}
