import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/repo/shelf/shelf_ability.dart';
import 'package:mornye/screens/repo/shelf/shelf_item.dart';
import 'package:mornye/screens/repo/shelf/shelf_parts.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/transition_tap_guard.dart';

/// The extensions whose service is being asked because somebody wanted to
/// know.
final shelfAskingProvider = NotifierProvider<ShelfAsking, Set<String>>(
  ShelfAsking.new,
);

class ShelfAsking extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  Future<void> ask(String id) async {
    if (state.contains(id)) return;
    state = {...state, id};
    try {
      await ref
          .read(extensionProvider.notifier)
          .checkExtensionHealth(id, force: true);
    } finally {
      if (ref.mounted) state = {...state}..remove(id);
    }
  }
}

/// What the rows of the list do.
abstract interface class ShelfRowActions {
  void openItem(ShelfItem item);
  void installItem(ShelfItem item);
  void updateItem(ShelfItem item);

  /// A pointer came to [item], or left it.
  void pointAt(ShelfItem item, {required bool over});

  /// Marks the icon of [item], which its page grows out of.
  GlobalKey iconKeyOf(ShelfItem item);
}

/// "On this phone" in the words of the device it is.
String shelfHereLabel(BuildContext context) => isDesktopPlatform
    ? context.l10n.shelfOnComputer
    : materialPhoneLayout(context)
    ? context.l10n.shelfOnPhone
    : context.l10n.shelfOnTablet;

/// Where one row or heading is.
@immutable
class _Seat {
  const _Seat(
    this.x,
    this.y,
    this.width,
    this.height, {
    this.corners = const (0, 0, 0, 0),
    this.alpha = 1,
  });

  final double x, y, width, height;

  /// How round each corner is, from inside a group to its outer edge.
  final (double, double, double, double) corners;
  final double alpha;

  _Seat moved({double down = 0, double? alpha}) => _Seat(
    x,
    y + down,
    width,
    height,
    corners: corners,
    alpha: alpha ?? this.alpha,
  );

  /// Between two seats [t] of the way, which may pass its end.
  static _Seat between(_Seat a, _Seat b, double t) {
    final even = t.clamp(0.0, 1.0);
    return _Seat(
      mix(a.x, b.x, t),
      mix(a.y, b.y, t),
      b.width,
      b.height,
      corners: (
        mix(a.corners.$1, b.corners.$1, even),
        mix(a.corners.$2, b.corners.$2, even),
        mix(a.corners.$3, b.corners.$3, even),
        mix(a.corners.$4, b.corners.$4, even),
      ),
      alpha: mix(a.alpha, b.alpha, math.min(1, even * 1.6)),
    );
  }

  BorderRadius get radius {
    Radius corner(double round) =>
        Radius.circular(mix(ShelfGroup.inner.x, ShelfGroup.outer.x, round));
    return BorderRadius.only(
      topLeft: corner(corners.$1),
      topRight: corner(corners.$2),
      bottomLeft: corner(corners.$3),
      bottomRight: corner(corners.$4),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _Seat &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height &&
      other.corners == corners &&
      other.alpha == alpha;

  @override
  int get hashCode => Object.hash(x, y, width, height, corners, alpha);
}

/// All rows follow one spring. Sample it once per frame, including when
/// the next filter catches the previous one on its way out.
class _Beat extends ChangeNotifier implements ValueListenable<double> {
  @override
  double value = 1;
  double leaving = 0;

  void start() {
    value = 0;
    leaving = 1;
  }

  void sample(double seconds) {
    value = springAt(seconds, stiffness: 170, damping: .86);
    leaving = 1 - segment(seconds, 0, .16);
    notifyListeners();
  }
}

/// The extensions of one tab as a sliver: what is installed, then what there
/// is to add. Rows go to their new places when the tab or the search changes.
class ShelfList extends ConsumerStatefulWidget {
  const ShelfList({
    super.key,
    required this.items,
    required this.ability,
    required this.query,
    required this.width,
    required this.columns,
    required this.actions,
    this.away,
    this.least = 0,
  });

  final List<ShelfItem> items;
  final ExtensionAbility? ability;
  final String query;

  /// How wide the list is.
  final double width;
  final int columns;
  final ShelfRowActions actions;

  /// The extension whose icon is on its own page now.
  final String? away;

  /// The least height the list takes, so that a page under a search does not
  /// slide away as the results get fewer.
  final double least;

  static double rowHeightOf(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return isDesktopPlatform
        ? math.max(
            64,
            scaler.scale(15.5) * 1.3 + scaler.scale(13.5) * 1.35 + 24,
          )
        : math.max(
            74,
            scaler.scale(16.5) * 1.3 + scaler.scale(14.5) * 1.35 + 28,
          );
  }

  @override
  ConsumerState<ShelfList> createState() => _ShelfListState();
}

class _ShelfListState extends ConsumerState<ShelfList>
    with SingleTickerProviderStateMixin {
  static const _here = '#here', _toAdd = '#add';
  static const _between = 20.0;
  static const _step = 220.0;

  late final Ticker _ticker = SteadyStartTicks(
    this,
    smoothGaps: true,
    catchUpAfter: const Duration(milliseconds: 200),
  ).createTicker(_tick);
  final _beat = _Beat();
  late final _travel = Animation<double>.fromValueListenable(_beat);
  Map<String, _Seat> _from = const {};
  Map<String, _Seat> _to = const {};
  Map<String, ShelfItem> _known = const {};
  List<ShelfItem>? _items;
  Record? _layout;
  Map<String, Widget> _nearby = {};
  double _height = 0;
  double? _width;

  @override
  void didUpdateWidget(ShelfList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.actions != oldWidget.actions) {
      _nearby.clear();
    } else if (widget.away != oldWidget.away) {
      // Only the travelling icon changes rows during the handoff.
      _nearby
        ..remove(oldWidget.away)
        ..remove(widget.away);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _beat.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final seconds = elapsed.inMicroseconds / 1e6 / MotionPace.timeScale;
    if (seconds > 1.1) {
      _ticker.stop();
      setState(() {
        _nearby.clear();
        _from = const {};
      });
      return;
    }
    _beat.sample(seconds);
  }

  _Seat? _seatOf(String key) {
    final to = _to[key];
    final from = _from[key];
    if (from == null) return to;
    if (to == null) {
      // What leaves does so where it stands.
      return from.moved(alpha: from.alpha * _beat.leaving);
    }
    return _Seat.between(from, to, _beat.value);
  }

  /// Gives every row its place, and starts it on its way there.
  void _aim(BuildContext context) {
    final l10n = context.l10n;
    final high = ShelfList.rowHeightOf(context);
    final heading = ShelfHeading.heightOf(context);
    final allowed = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    final layout = (
      widget.items,
      widget.ability,
      widget.query,
      widget.columns,
      widget.width,
      l10n,
      high,
      heading,
      allowed,
    );
    if (layout == _layout) return;
    _layout = layout;
    _nearby.clear();
    final shown = [
      for (final item in widget.items)
        if (item.brings(widget.ability) && item.matches(widget.query, l10n))
          item,
    ];
    final columns = widget.columns;
    const gap = ShelfGroup.gap;
    final wide = (widget.width - gap * (columns - 1)) / columns;
    final seats = <String, _Seat>{};
    var y = 0.0;
    void section(String key, List<ShelfItem> items) {
      if (items.isEmpty) return;
      seats[key] = _Seat(0, y, widget.width, heading);
      y += heading;
      final count = items.length;
      for (final (index, item) in items.indexed) {
        final column = index % columns;
        final top = index < columns, bottom = index + columns >= count;
        final start = column == 0;
        final end = column == columns - 1 || index == count - 1;
        double round(bool a, bool b) => a && b ? 1 : 0;
        seats[item.key] = _Seat(
          column * (wide + gap),
          y + index ~/ columns * (high + gap),
          wide,
          high,
          corners: (
            round(top, start),
            round(top, end),
            round(bottom, start),
            round(bottom, end),
          ),
        );
      }
      y += (count / columns).ceil() * (high + gap) + _between;
    }

    section(_here, [
      for (final item in shown)
        if (item.installed) item,
    ]);
    section(_toAdd, [
      for (final item in shown)
        if (!item.installed) item,
    ]);
    _height = y;
    if (!identical(_items, widget.items)) {
      // Keep removed offers only while they can still leave a visible seat.
      _items = widget.items;
      _known = {
        for (final key in _known.keys)
          if (_from.containsKey(key) || _to.containsKey(key)) key: _known[key]!,
        for (final item in widget.items) item.key: item,
      };
    }
    final resized = _width != widget.width;
    _width = widget.width;
    if (_same(seats) && (allowed || _from.isEmpty)) return;
    final moves = !resized && (_to.isNotEmpty || _from.isNotEmpty) && allowed;
    if (moves) {
      var late = 0;
      _from = {
        for (final MapEntry(:key, value: seat) in seats.entries)
          key: _seatOf(key) ?? seat.moved(down: 22 + 4.0 * late++, alpha: 0),
        for (final key in {..._from.keys, ..._to.keys})
          if (!seats.containsKey(key)) key: ?_seatOf(key),
      }..removeWhere((key, seat) => !seats.containsKey(key) && seat.alpha == 0);
      _beat.start();
      if (_ticker.isActive) _ticker.stop();
      unawaited(_ticker.start().orCancel.catchError((Object _) {}));
    } else {
      if (_ticker.isActive) _ticker.stop();
      _from = const {};
    }
    _to = seats;
  }

  bool _same(Map<String, _Seat> seats) =>
      seats.length == _to.length &&
      seats.entries.every((entry) => _to[entry.key] == entry.value);

  Animation<double> _opacity(_Seat from, bool leaves) {
    if (leaves) {
      return Animation<double>.fromValueListenable(
        _beat,
        transformer: (_) => from.alpha * _beat.leaving,
      );
    }
    if (from.alpha == 1) return kAlwaysCompleteAnimation;
    return Animation<double>.fromValueListenable(
      _beat,
      transformer: (t) => mix(from.alpha, 1, (t * 1.6).clamp(0, 1)),
    );
  }

  Animation<Offset> _shift(_Seat from, _Seat base) {
    if (from.x == base.x && from.y == base.y) {
      return const AlwaysStoppedAnimation(Offset.zero);
    }
    return _travel.drive(
      Tween<Offset>(
        begin: Offset(
          base.width > 0 ? (from.x - base.x) / base.width : 0,
          (from.y - base.y) / base.height,
        ),
        end: Offset.zero,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _aim(context);
    final view = MediaQuery.heightOf(context);
    final empty = _to.isEmpty;
    final height = math.max(
      widget.least,
      empty ? ShelfHeading.heightOf(context) + 60 : _height,
    );
    return SliverLayoutInfoBuilder<int>(
      select: (constraints) => constraints.scrollOffset ~/ _step,
      builder: (context, step) {
        final top = step * _step - 260;
        final bottom = (step + 1) * _step + view + 260;
        bool near(_Seat? seat) =>
            seat != null && seat.y < bottom && seat.y + seat.height > top;
        // Retain only the viewport and the same small margin on either side.
        // A heading also reads the device class from this layout context.
        _nearby = {
          for (final key in {..._from.keys, ..._to.keys})
            if (near(_to[key]) || near(_from[key]))
              key: key == _here || key == _toAdd
                  ? _seated(context, key)
                  : _nearby[key] ?? _seated(context, key),
        };
        return SliverToBoxAdapter(
          child: SizedBox(
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (empty)
                  Positioned(
                    left: 4,
                    right: 4,
                    top: 14,
                    child: Text(
                      widget.query.trim().isEmpty
                          ? context.l10n.shelfNobodyBrings
                          : context.l10n.storeEmptyNoResults,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ..._nearby.values,
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _seated(BuildContext context, String key) {
    final base = (_to[key] ?? _from[key])!;
    final item = _known[key];
    final leaves = !_to.containsKey(key);
    final Widget child;
    if (key == _here) {
      child = ShelfHeading(shelfHereLabel(context));
    } else if (key == _toAdd) {
      child = ShelfHeading(context.l10n.shelfToAdd);
    } else {
      child = _RowBody(
        item: item!,
        actions: widget.actions,
        away: widget.away == key,
        keyed: !leaves,
      );
    }
    final from = _from[key] ?? base;
    final corners = from.corners != base.corners;
    return Positioned(
      key: ValueKey(key),
      left: base.x,
      top: base.y,
      width: base.width,
      height: base.height,
      child: _RowFade(
        opacity: _opacity(from, leaves),
        leaves: leaves,
        child: RepaintingSlideTransition(
          position: _shift(from, base),
          child: AnimatedBuilder(
            animation: corners ? _travel : kAlwaysCompleteAnimation,
            builder: (context, child) {
              if (item == null) return child!;
              final seat = corners
                  ? _Seat.between(from, base, _beat.value)
                  : base;
              return _RowFrame(
                radius: seat.radius,
                onTap: () => widget.actions.openItem(item),
                child: child!,
              );
            },
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Keep the control and its ink in place across filter changes. A departing
/// row loses even a press that began before the change.
class _RowFade extends StatefulWidget {
  const _RowFade({
    required this.opacity,
    required this.leaves,
    required this.child,
  });

  final Animation<double> opacity;
  final bool leaves;
  final Widget child;

  @override
  State<_RowFade> createState() => _RowFadeState();
}

class _RowFadeState extends State<_RowFade> {
  late ControlFade _fade = ControlFade(widget.opacity);

  @override
  void didUpdateWidget(_RowFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.opacity != widget.opacity) {
      _fade.dispose();
      _fade = ControlFade(widget.opacity);
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _fade.controls(
    current: !widget.leaves,
    child: FadeTransition(opacity: widget.opacity, child: widget.child),
  );
}

/// The ground of a row, which gives under a finger.
class _RowFrame extends StatelessWidget {
  const _RowFrame({
    required this.radius,
    required this.onTap,
    required this.child,
  });

  final BorderRadius radius;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExpressivePressable(
    color: settingsGroupColor(context),
    shape: RoundedRectangleBorder(borderRadius: radius),
    pressedShape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(22)),
    ),
    onTap: onTap,
    child: child,
  );
}

/// One extension: its icon, its name, how it is, and the one thing to do.
class _RowBody extends ConsumerWidget {
  const _RowBody({
    required this.item,
    required this.actions,
    required this.away,
    required this.keyed,
  });

  final ShelfItem item;
  final ShelfRowActions actions;
  final bool away;

  /// Whether the icon is the one a page grows out of.
  final bool keyed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mouse = isDesktopPlatform;
    final asking = ref.watch(
      shelfAskingProvider.select((asked) => asked.contains(item.id)),
    );
    final size = mouse ? 42.0 : 48.0;
    final dim = item.off && !item.busy ? .55 : 1.0;
    final row = Padding(
      padding: const EdgeInsetsDirectional.only(start: 14, end: 14),
      child: Row(
        children: [
          Opacity(
            opacity: away ? 0 : dim,
            child: ShelfIconBox(
              item.id,
              key: keyed ? actions.iconKeyOf(item) : null,
              size: size,
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: mouse ? 15.5 : 16.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -.1,
                    color: scheme.onSurface.withValues(alpha: dim),
                  ),
                ),
                ShelfLine(
                  shelfRowLine(context.l10n, item, asking: asking),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: mouse ? 13.5 : 14.5,
                    height: 1.35,
                    color: item.troubled && !item.busy
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          ShelfSnug(
            child: _RowAction(item: item, actions: actions, asking: asking),
          ),
        ],
      ),
    );
    if (!mouse) return row;
    return MouseRegion(
      onEnter: (_) => actions.pointAt(item, over: true),
      onExit: (_) => actions.pointAt(item, over: false),
      child: row,
    );
  }
}

/// How [item] is, or what it brings while there is nothing to say.
String shelfRowLine(
  AppLocalizations l10n,
  ShelfItem item, {
  bool asking = false,
}) {
  if (item.busy) {
    return item.installed
        ? l10n.shelfGetting(item.newest)
        : l10n.shelfInstalling;
  }
  if (item.off) return l10n.audioInfoOff;
  if (item.broken) return l10n.shelfNotStarting;
  if (item.silent) {
    return asking ? l10n.shelfAsking : l10n.shelfNotAnswering;
  }
  if (item.hasUpdate) return l10n.shelfVersionReady(item.newest);
  if (!item.installed && item.offer!.requiresNewerApp) {
    return l10n.shelfNeedsApp(item.offer!.minAppVersion ?? '');
  }
  return item.summary(l10n);
}

class _RowAction extends ConsumerWidget {
  const _RowAction({
    required this.item,
    required this.actions,
    required this.asking,
  });

  final ShelfItem item;
  final ShelfRowActions actions;
  final bool asking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final mouse = isDesktopPlatform;
    final (String state, Widget action) = switch (item) {
      _ when item.busy => (
        'busy',
        SizedBox.square(
          dimension: mouse ? 40 : 48,
          child: Center(
            child: AppLoadingIndicator(size: 30, color: scheme.primary),
          ),
        ),
      ),
      _ when item.silent => (
        'check',
        ShelfButton(
          label: l10n.shelfCheck,
          height: mouse ? 34 : 38,
          color: scheme.errorContainer,
          ink: scheme.onErrorContainer,
          onPressed: asking
              ? null
              : () => ref.read(shelfAskingProvider.notifier).ask(item.id),
        ),
      ),
      _ when item.hasUpdate => (
        'update',
        ShelfButton(
          label: l10n.storeUpdate,
          height: mouse ? 34 : 38,
          color: scheme.primaryContainer,
          ink: scheme.onPrimaryContainer,
          onPressed: () => actions.updateItem(item),
        ),
      ),
      _ when !item.installed && !item.offer!.requiresNewerApp => (
        'add',
        AppIconButton.filledTonal(
          icon: const Icon(Icons.add),
          tooltip: l10n.storeInstall,
          onPressed: () => actions.installItem(item),
        ),
      ),
      _ => ('', const SizedBox.shrink()),
    };
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 220), Curves.easeOutCubic),
    );
    return Padding(
      padding: EdgeInsetsDirectional.only(start: state.isEmpty ? 0 : 10),
      child: AnimatedSwitcher(
        duration: motion.duration,
        switchInCurve: motion.curve,
        switchOutCurve: motion.curve.flipped,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: .7, end: 1).animate(animation),
            child: child,
          ),
        ),
        child: KeyedSubtree(key: ValueKey(state), child: action),
      ),
    );
  }
}

/// The list while the repositories are read for the first time.
class ShelfListSkeleton extends StatelessWidget {
  const ShelfListSkeleton({super.key, required this.columns});

  final int columns;

  @override
  Widget build(BuildContext context) {
    final high = ShelfList.rowHeightOf(context);
    final size = isDesktopPlatform ? 42.0 : 48.0;
    Widget row(int index) => SizedBox(
      height: high,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            SkeletonBox(width: size, height: size, borderRadius: size * .27),
            const SizedBox(width: 15),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  SkeletonBox(width: 110 + index * 37 % 60, height: 14),
                  SkeletonBox(width: 150 + index * 53 % 70, height: 11),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(top: ShelfHeading.heightOf(context)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: ShelfGroup.gap,
        children: [
          for (var column = 0; column < columns; column++)
            Expanded(
              child: ShelfGroup(
                children: [for (var i = 0; i < 6; i++) row(i + column * 6)],
              ),
            ),
        ],
      ),
    );
  }
}
