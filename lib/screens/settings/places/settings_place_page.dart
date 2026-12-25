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
import 'package:mornye/screens/settings/places/place_facts.dart';
import 'package:mornye/screens/settings/places/place_geometry.dart';
import 'package:mornye/screens/settings/places/place_keys.dart';
import 'package:mornye/screens/settings/places/place_motion.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/place_pull.dart';
import 'package:mornye/screens/settings/places/place_tabs.dart';
import 'package:mornye/screens/settings/places/place_tile.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/screens/settings/places/settings_place_search.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_part_scope.dart';

part 'settings_place_upright.dart';
part 'settings_place_beside.dart';

/// An open place of Settings: the picture of the part in view, the parts to
/// choose from and their options.
class SettingsPlacePage extends ConsumerStatefulWidget {
  const SettingsPlacePage({super.key, required this.route});

  final SettingsPlaceRoute route;

  @override
  ConsumerState<SettingsPlacePage> createState() => _SettingsPlacePageState();
}

class _SettingsPlacePageState extends ConsumerState<SettingsPlacePage>
    with TickerProviderStateMixin {
  SettingsPlaceRoute get _route => widget.route;
  Animation<double> get _opening => _route.opening;

  late SettingsPlace _place = _route.place.value;
  late SettingsPart _part = _route.part ?? _place.parts.first;
  late String? _target = _route.target;

  /// Whether the style went to one without places, and the page with it.
  bool _left = false;

  /// The part an upright page lists: the one before while its rows leave.
  late SettingsPart _listed = _part;

  /// Counts the lists shown, so a new one starts with rows of its own.
  int _list = 0;

  final _scroll = ScrollController();
  late final _pull = PlacePull(_route);

  /// The seconds since the rows came in.
  late final _entrance = AnimationController(
    vsync: this,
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
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 260),
  );
  PartChange? _change;

  /// One place taking the place of another beside the navigation.
  late final _switching = AnimationController.unbounded(vsync: this, value: 1);
  final _shareFrom = <SettingsPlace, double>{};

  /// How far a finger holds the picture to the side.
  final _drag = ValueNotifier<double>(0);
  late final AnimationController _dragBack = AnimationController.unbounded(
    vsync: this,
  )..addListener(() => _drag.value = _dragBack.value);

  // Beside the navigation, the part a tab or a touch chose keeps its picture
  // until the list moves on.
  final _headings = <SettingsPart, GlobalKey>{};
  double? _heldAt;
  bool _leading = false;

  /// The button or field that the search grows out of.
  final _searchFrom = GlobalKey();

  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_followList);
    HardwareKeyboard.instance.addHandler(_onKey);
    _route.onSearch = _search;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _enterRows(delay: _opening.isCompleted ? 0 : .12);
      if (_route.part case final part? when settingsPlaceBeside(context)) {
        if (_target == null) _leadTo(part, at: 0);
        _heldAt = double.infinity;
      }
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _route.onSearch = null;
    _scroll.dispose();
    _entrance.dispose();
    _shown.dispose();
    _changing.dispose();
    _switching.dispose();
    _dragBack.dispose();
    _drag.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (!mounted || !_route.isCurrent) return false;
    if (!settingsPlaceBeside(context)) return false;
    final place = placeForKey(event, settingsPlaces(ref));
    if (place == null) return false;
    _openPlace(place);
    return true;
  }

  void _enterRows({double delay = 0}) {
    if (_still) {
      _entrance.value = _entrance.upperBound;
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
  void _setPart(SettingsPart part) {
    if (part == _part) return;
    final parts = _place.parts;
    _change = PartChange(
      _part,
      (parts.indexOf(part) - parts.indexOf(_part)).sign,
      _changing.view,
    );
    setState(() => _part = part);
    if (_still) {
      _changing.value = 1;
    } else {
      _changing.duration = MotionPace.duration(
        const Duration(milliseconds: 260),
      );
      unawaited(_changing.forward(from: 0));
    }
    ref.read(placeMotionProvider).wake();
  }

  /// Opens [part] alone, as an upright page shows it.
  Future<void> _openPart(
    SettingsPart part, {
    double from = 0,
    String? target,
  }) async {
    if (part == _part) return;
    _setPart(part);
    if (from != 0) _settleDrag(from);
    if (!_still) {
      _shown.duration = MotionPace.duration(const Duration(milliseconds: 90));
      await _shown.reverse().orCancel.catchError((_) {});
      if (!mounted) return;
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
    _entrance.value = 0;
    if (_scroll.hasClients && _scroll.offset != kept) _scroll.jumpTo(kept);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _enterRows();
      if (kept > 0 && target == null && _scroll.hasClients) _scrollTo(0);
    });
  }

  double get _headTravel =>
      PlaceHead(top: 0, phone: materialPhoneLayout(context)).travel;

  void _scrollTo(double offset) {
    final motion = AppMotion.surface(context);
    if (motion.duration == Duration.zero) {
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
    ref.read(placeMotionProvider).wake();
  }

  /// Where [part] starts in the list, or null before it is laid out.
  double? _startOf(SettingsPart part) {
    final box = _headings[part]?.currentContext?.findRenderObject();
    if (box is! RenderSliver) return null;
    final first = _headings[_partsOf(_place).first]?.currentContext
        ?.findRenderObject();
    return box.constraints.precedingScrollExtent -
        (first is RenderSliver ? first.constraints.precedingScrollExtent : 0);
  }

  void _leadTo(SettingsPart part, {double? at}) {
    _setPart(part);
    if (!_scroll.hasClients) return;
    final start = _startOf(part);
    if (start == null) return;
    final offset = math.min(start, _scroll.position.maxScrollExtent);
    _heldAt = offset;
    if (at != null) {
      _scroll.jumpTo(offset);
      return;
    }
    _leading = true;
    final motion = AppMotion.surface(context);
    if (motion.duration == Duration.zero) {
      _scroll.jumpTo(offset);
      _leading = false;
      return;
    }
    unawaited(
      _scroll
          .animateTo(offset, duration: motion.duration, curve: motion.curve)
          .whenComplete(() => _leading = false),
    );
  }

  /// The picture follows the part that the list has come to.
  void _followList() {
    if (!settingsPlaceBeside(context) || _leading || !_scroll.hasClients) {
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
    SettingsPart? found;
    for (final part in _partsOf(_place)) {
      if ((_startOf(part) ?? double.infinity) <= line) found = part;
    }
    if (found != null) _setPart(found);
  }

  /// A touch on an option shows the picture of its part.
  void _touched(double y) {
    if (!_scroll.hasClients) return;
    SettingsPart? found;
    for (final part in _partsOf(_place)) {
      if ((_startOf(part) ?? double.infinity) <= y + _scroll.offset) {
        found = part;
      }
    }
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
    final facts = watchPlaceFacts(context, ref);
    // A part can go with the player that has it.
    if (!parts.contains(_part)) {
      _part = _listed = parts.first;
      _change = null;
    }
    return PlaceViewer(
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
                  opacity: _opening.drive(const _Ramp(.15, .75)),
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
                  : _PlaceUpright(page: this, parts: parts, facts: facts),
              if (defaultTargetPlatform != TargetPlatform.android)
                _EdgeBack(route: _route),
            ],
          ),
        ),
      ),
    );
  }

  /// The options of [part], as the slivers of a place.
  Widget _partSliver(SettingsPart part) => SettingsPartScope(
    entrance: _entrance,
    named: part.title(context.l10n),
    child: MornyeSettingsTheme(
      child: PageColumn(active: true, child: settingsPartSliver(part)),
    ),
  );

  /// [child] with the row a search leads to marked.
  Widget _marked(Widget child) => _target == null
      ? child
      : SettingsSearchHighlightScope(targetLabel: _target!, child: child);
}

/// 0 up to [from] and 1 past [to], also where the opening springs over.
class _Ramp extends Animatable<double> {
  const _Ramp(this.from, this.to);

  final double from;
  final double to;

  @override
  double transform(double t) => ((t - from) / (to - from)).clamp(0.0, 1.0);
}

/// Where the opening shows the options and what belongs to them.
const _rowsRamp = _Ramp(.5, .95);

/// The place's name under or beside its picture.
const _nameRamp = _Ramp(.46, .85);

/// The leading edge of a page without a system back swipe of its own.
class _EdgeBack extends StatelessWidget {
  const _EdgeBack({required this.route});

  final SettingsPlaceRoute route;

  static const double _width = 22;

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform) return const SizedBox.shrink();
    final forward = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    var drawn = 0.0;
    return PositionedDirectional(
      start: 0,
      top: 0,
      bottom: 0,
      width: _width,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (_) => drawn = 0,
        onHorizontalDragUpdate: (details) {
          drawn = math.max(0, drawn + details.primaryDelta! * forward);
          final width = MediaQuery.widthOf(context);
          route.holdAt(route.backSwipeValue(drawn / (width * .9)));
        },
        onHorizontalDragEnd: (details) => route.letGo(
          close: drawn > 100 || details.primaryVelocity! * forward > 550,
        ),
        onHorizontalDragCancel: () => route.letGo(close: false),
      ),
    );
  }
}
