import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopScopeCapsule;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/settings_group.dart'
    show
        SettingsGroupOnSheet,
        materialPhoneLayout,
        materialRefreshedLayout,
        settingsRowsConnected;

/// A single tonal selection inside a sheet, without a second glass layer.
///
/// In the refreshed Material style the chip gives under a press, a held
/// press tints it and its fill and label ease to the new selection; in an
/// [AppChoiceChipGroup] the selection travels between chips.
class AppChoiceChip extends StatelessWidget {
  const AppChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.singleChoice = false,
    this.icon,
    this.count,
    this.leading,
    this.recommended = false,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final bool singleChoice;
  final Widget? icon;
  final int? count;

  /// Drawn before the label in place of [icon] and not tinted: a service's
  /// picture (about 18 dp) or a status dot ([AppChoiceChipDot]).
  final Widget? leading;

  /// Marks the choice the app suggests with a small star after the label;
  /// screen readers hear it too.
  final bool recommended;

  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  /// The star of a [recommended] chip, in the size and colour around it.
  Widget _star(BuildContext context, {double? size, Color? color}) => Tooltip(
    message: context.l10n.choiceRecommended,
    excludeFromSemantics: true,
    child: AppIcon(Icons.star_rounded, size: size, color: color),
  );

  /// A [recommended] chip is heard as one, with the mark as its hint.
  Widget _announced(BuildContext context, Widget chip) => recommended
      ? MergeSemantics(
          child: Semantics(hint: context.l10n.choiceRecommended, child: chip),
        )
      : chip;

  /// Between the roles of a quiet and a chosen phone chip, [shown] of the
  /// way to chosen; exact at either end.
  static Color _mix(Color rest, Color chosen, double shown) => shown <= 0
      ? rest
      : shown >= 1
      ? chosen
      : Color.lerp(rest, chosen, shown)!;

  /// The theme of a phone chip [shown] of the way to chosen: the low fill
  /// and the quiet label ease into the selected container and its content
  /// colour, and back. At rest it is the theme's own pill. [fill] replaces
  /// the eased fill; [tints] drops the package's flat press layer for the
  /// chip's own tint, which carries into the selection.
  static M3EThemeData _phoneTheme(
    M3EThemeData m3e, {
    required Color quiet,
    required bool selected,
    required double shown,
    Color? fill,
    bool tints = false,
  }) {
    final scheme = m3e.colorScheme;
    final container = fill ?? _mix(quiet, scheme.secondaryContainer, shown);
    final content = _mix(
      scheme.onSurfaceVariant,
      scheme.onSecondaryContainer,
      shown,
    );
    return m3e.copyWith(
      colorScheme: selected
          ? scheme.copyWith(
              surfaceContainerLow: quiet,
              secondaryContainer: container,
              onSecondaryContainer: content,
            )
          : scheme.copyWith(
              surfaceContainerLow: container,
              onSurfaceVariant: content,
            ),
      chipTheme: m3e.chipTheme.copyWith(
        cornerRadius: m3e.chipTheme.height / 2,
        elevatedElevation: 0,
        pressedStateLayerOpacity: tints ? 0 : null,
      ),
    );
  }

  /// Straight on a phone sheet a quiet chip takes the step a group takes
  /// there, so it shows without a box; in a group it keeps the theme's fill.
  static Color? _sheetFill(BuildContext context) =>
      materialPhoneLayout(context) &&
          SettingsGroupOnSheet.of(context) &&
          !settingsRowsConnected(context)
      ? Theme.of(context).colorScheme.surfaceContainerHigh
      : null;

  @override
  Widget build(BuildContext context) {
    if (materialExpressiveEnabled(context) && label is Text) {
      final text = label as Text;
      final colors = Theme.of(context).colorScheme;
      final refreshed = materialRefreshedLayout(context);
      final sheetFill = _sheetFill(context);
      final trailing = recommended
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [if (count != null) Text('$count'), _star(context)],
            )
          : count == null
          ? null
          : Text('$count');
      final leadingMark =
          leading ?? (icon == null ? null : symbolIconWidget(icon!));
      M3EChip chipWith(Widget? leading) => M3EChip(
        label: text.data ?? text.textSpan?.toPlainText() ?? '',
        leading: leading,
        trailing: trailing,
        type: M3EChipType.filter,
        selected: selected,
        // Outside TV an unselected chip takes the elevated chip's
        // neutral fill in place of the outline.
        elevated: refreshed && !selected,
        onPressed: onSelected == null ? null : () => onSelected!(!selected),
      );
      return MaterialExpressiveScope(
        child: Builder(
          builder: (context) {
            if (!refreshed) return _announced(context, chipWith(leadingMark));
            // The theme's pill, as the reduced-motion chip draws it: the
            // selected container when chosen, else the low fill; no outline
            // or shadow. A press tints the fill toward the selection and a
            // new selection eases on from there, the chip gives under a
            // press, and a band around it takes taps up to 48 dp without
            // laying out larger.
            return _announced(
              context,
              _TapBand(
                minExtent: context.tokens.minTouchTarget,
                child: PhonePressGive(
                  enabled: onSelected != null,
                  child: _RefreshedChip(
                    selected: selected,
                    enabled: onSelected != null,
                    quiet: sheetFill ?? colors.surfaceContainerLow,
                    leading: leadingMark,
                    // A picture or dot keeps its own colours.
                    tintsLeading: leading == null,
                    chip: chipWith,
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    if (!context.isMornye) {
      final icon =
          leading ?? (this.icon == null ? null : symbolIconWidget(this.icon!));
      final content = count == null && !recommended
          ? label
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                label,
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text('$count'),
                ],
                if (recommended) ...[
                  const SizedBox(width: 6),
                  _star(context, size: 16),
                ],
              ],
            );
      final sheetFill = _sheetFill(context);
      final themed = ChipTheme.of(context).color;
      final color = sheetFill == null
          ? null
          : WidgetStateProperty.resolveWith<Color?>(
              (states) =>
                  states.contains(WidgetState.selected) ||
                      states.contains(WidgetState.disabled)
                  ? themed?.resolve(states)
                  : sheetFill,
            );
      if (singleChoice) {
        return _announced(
          context,
          ChoiceChip(
            label: content,
            avatar: icon,
            color: color,
            selected: selected,
            onSelected: onSelected,
          ),
        );
      }
      return _announced(
        context,
        FilterChip(
          label: content,
          avatar: icon,
          color: color,
          selected: selected,
          onSelected: onSelected,
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    if (isDesktopPlatform) {
      // A computer's scope capsule: small and gray, the chosen one darker.
      return _announced(
        context,
        Semantics(
          selected: selected,
          child: DesktopScopeCapsule(
            selected: selected,
            onPressed: onSelected == null ? null : () => onSelected!(!selected),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 5)],
                Flexible(child: label),
                if (count != null) ...[
                  const SizedBox(width: 5),
                  Text('$count'),
                ],
                if (recommended) ...[
                  const SizedBox(width: 5),
                  _star(context, size: 12),
                ],
              ],
            ),
          ),
        ),
      );
    }
    final foreground = onSelected == null
        ? scheme.onSurfaceVariant
        : selected
        ? scheme.primary
        : scheme.onSurface;
    return _announced(
      context,
      Semantics(
        selected: selected,
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          borderRadius: BorderRadius.circular(24),
          color: selected
              ? scheme.primary.withValues(alpha: 0.12)
              : MornyeTheme.controlFill(context),
          disabledColor: MornyeTheme.controlFill(context, enabled: false),
          onPressed: onSelected == null ? null : () => onSelected!(!selected),
          child: DefaultTextStyle(
            style: Theme.of(context).textTheme.bodyMedium!.copyWith(
              color: foreground,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 8),
                ] else if (icon != null) ...[
                  icon!,
                  const SizedBox(width: 8),
                ],
                if (selected) ...[
                  Icon(CupertinoIcons.check_mark, size: 18, color: foreground),
                  const SizedBox(width: 8),
                ],
                Flexible(child: label),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text('$count'),
                ],
                if (recommended) ...[
                  const SizedBox(width: 6),
                  _star(context, size: 12, color: foreground),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How far toward chosen a press tints a chip's fill, so a pick eases on
/// from the tint instead of dropping back to the resting fill first.
const _pressTint = 0.4;

/// A refreshed Material chip's colours: a press tints the fill toward the
/// selection, a new selection eases on from there on the effects spring,
/// and in an [AppChoiceChipGroup] the chosen fill travels in from the old
/// chip instead.
class _RefreshedChip extends StatefulWidget {
  const _RefreshedChip({
    required this.selected,
    required this.enabled,
    required this.quiet,
    required this.leading,
    required this.tintsLeading,
    required this.chip,
  });

  final bool selected;
  final bool enabled;

  /// The fill of an unselected chip at rest.
  final Color quiet;
  final Widget? leading;

  /// Whether [leading] is an icon that moves between the chip's colours.
  final bool tintsLeading;

  /// The package chip with this leading mark.
  final M3EChip Function(Widget? leading) chip;

  @override
  State<_RefreshedChip> createState() => _RefreshedChipState();
}

/// A member's part in the selection travelling in an [AppChoiceChipGroup].
enum AppChoiceGroupRole {
  /// At rest, or only passed over: it shows its own fill.
  own,

  /// The travelling fill sets out from it: its own fill shows unchosen.
  leaving,

  /// The travelling fill is on its way to it: it holds its own fill until
  /// the fill arrives, then takes it over unseen.
  arriving,
}

/// Lets a single-choice control join an [AppChoiceChipGroup] as an
/// [AppChoiceChip] does, so one travel serves every kind of choice.
///
/// The state reports [choiceSelected], rebuilds with [choiceGroup], wraps
/// its drawn pill (inside its press give, under its label) in
/// [choiceGroupPill], and sets its own fill by [choiceGroupRole]; a label
/// takes the chosen colour by [choiceGroupCoverage].
mixin AppChoiceGroupMember<T extends StatefulWidget> on State<T> {
  final _entry = _ChipEntry();
  _ChipGroup? _group;
  AppChoiceGroupRole _role = AppChoiceGroupRole.own;
  bool _reported = false;

  /// Whether the control is chosen.
  bool get choiceSelected;

  /// The group to rebuild with while its fill travels; null outside one.
  Listenable? get choiceGroup => _group;

  /// Whether a fill is travelling in the group now.
  bool get choiceGroupTravelling => _group?.travelling ?? false;

  AppChoiceGroupRole get choiceGroupRole => _role;

  /// How much of the control's width the travelling fill covers, 0 to 1.
  double get choiceGroupCoverage => _group?.coverage(_entry) ?? 0;

  /// Whether a change of [choiceSelected] since [oldWidget] sets the fill
  /// travelling; false where the control already shows its new state, such
  /// as a pill that followed a swipe.
  @protected
  bool choiceTravels(covariant T oldWidget) => true;

  /// Called after the group joins or leaves, or [choiceGroupRole] changes.
  @protected
  void didChangeChoiceGroup(AppChoiceGroupRole previous) {}

  /// [child], the control's drawn pill, with the control's share of the
  /// travelling fill painted under it in [travelling]; [fill], the
  /// control's own fill, is painted first in [shape] (a stadium when null)
  /// unless transparent.
  @protected
  Widget choiceGroupPill({
    required Color fill,
    required Color travelling,
    required Widget child,
    ShapeBorder? shape,
  }) {
    final group = _group;
    if (group == null) return child;
    return _GroupPill(
      entry: _entry,
      group: group,
      fill: fill,
      travelling: travelling,
      shape: shape,
      child: child,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final group = _ChipGroupScope.maybeOf(context);
    if (identical(group, _group)) return;
    _group?.removeListener(_onGroup);
    _group?.remove(_entry);
    _group = group;
    final previous = _role;
    _role = AppChoiceGroupRole.own;
    _reported = choiceSelected;
    group?.add(_entry, selected: _reported);
    group?.addListener(_onGroup);
    didChangeChoiceGroup(previous);
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = choiceSelected;
    if (selected == _reported) return;
    _reported = selected;
    _group?.changed(
      _entry,
      selected: selected,
      travel: choiceTravels(oldWidget),
      lead: AppMotion.surface(context),
      trail: AppMotion.spatial(context, AppChoiceChip._still),
    );
  }

  @override
  void dispose() {
    _group?.removeListener(_onGroup);
    _group?.remove(_entry);
    super.dispose();
  }

  void _onGroup() {
    final group = _group!;
    final role = group.leaving(_entry)
        ? AppChoiceGroupRole.leaving
        : group.arriving(_entry)
        ? AppChoiceGroupRole.arriving
        : AppChoiceGroupRole.own;
    if (role == _role) return;
    final previous = _role;
    _role = role;
    didChangeChoiceGroup(previous);
  }
}

class _RefreshedChipState extends State<_RefreshedChip>
    with SingleTickerProviderStateMixin, AppChoiceGroupMember<_RefreshedChip> {
  /// The chip's own fill, from quiet (0) to chosen (1).
  late final AnimationController _fill = AnimationController(
    vsync: this,
    value: widget.selected ? 1 : 0,
  );
  late Listenable _changes = _fill;
  bool _held = false;
  Timer? _tintDelay;

  AppMotionSpec _ease() => AppMotion.effects(context, AppChoiceChip._still);

  @override
  bool get choiceSelected => widget.selected;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ease().duration == Duration.zero) {
      _held = false;
      _fill.value = widget.selected ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(_RefreshedChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A rebuild around a moving chip must not start its ease over.
    if (widget.selected == oldWidget.selected &&
        widget.enabled == oldWidget.enabled) {
      return;
    }
    if (!widget.enabled) {
      _tintDelay?.cancel();
      _tintDelay = null;
      _held = false;
    }
    _settle();
  }

  @override
  void dispose() {
    _tintDelay?.cancel();
    _fill.dispose();
    super.dispose();
  }

  void _onHeld(bool held) {
    if (!mounted) return;
    _tintDelay?.cancel();
    _tintDelay = null;
    if (held) {
      // Only a finger that stays tints, so the start of a scroll does not.
      _tintDelay = Timer(kPressTimeout, () {
        _tintDelay = null;
        if (!mounted) return;
        _held = true;
        _settle();
      });
      return;
    }
    if (!_held) return;
    _held = false;
    _settle();
  }

  /// Eases the chip's own fill to where it rests now.
  void _settle() {
    if (choiceGroupRole != AppChoiceGroupRole.own) return;
    final target = widget.selected
        ? 1.0
        : _held
        ? _pressTint
        : 0.0;
    if (_fill.value == target && !_fill.isAnimating) return;
    final ease = _ease();
    if (ease.duration == Duration.zero) {
      _fill.value = target;
    } else {
      _fill.animateTo(target, duration: ease.duration, curve: ease.curve);
    }
  }

  @override
  void didChangeChoiceGroup(AppChoiceGroupRole previous) {
    final group = choiceGroup;
    _changes = group == null ? _fill : Listenable.merge([_fill, group]);
    switch (choiceGroupRole) {
      case AppChoiceGroupRole.leaving:
        // The travelling fill sets out over this chip and covers it.
        _fill.value = 0;
      case AppChoiceGroupRole.arriving:
        // Held at the press tint until the travelling fill covers it.
        if (_fill.value < _pressTint) {
          final ease = _ease();
          _fill.animateTo(
            _pressTint,
            duration: ease.duration,
            curve: ease.curve,
          );
        } else {
          _fill.stop();
        }
      case AppChoiceGroupRole.own:
        if (previous == AppChoiceGroupRole.arriving && widget.selected) {
          // The travelling fill has arrived over it: take it over unseen.
          _fill.value = 1;
        } else {
          _settle();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final m3e = M3ETheme.of(context);
    final scheme = m3e.colorScheme;
    final tints = _ease().duration > Duration.zero;
    // The group ticks every chip, even those on other lines. Reuse the
    // whole face while its colours stand still. A parent or theme change
    // builds a fresh closure so new labels and actions always get through.
    double? lastFill;
    double? lastShown;
    late Widget face;
    return PressTracker(
      enabled: widget.enabled && tints,
      onHighlightChanged: _onHeld,
      child: AnimatedBuilder(
        animation: _changes,
        builder: (context, _) {
          final grouped = choiceGroup != null;
          final fill = _fill.value;
          // A label crosses as the travelling fill passes over it.
          final shown = math.max(fill, choiceGroupCoverage);
          if (lastFill == fill && lastShown == shown) return face;
          lastFill = fill;
          lastShown = shown;
          final leading = widget.leading;
          final chip = M3ETheme(
            data: AppChoiceChip._phoneTheme(
              m3e,
              quiet: widget.quiet,
              selected: widget.selected,
              shown: shown,
              fill: grouped ? Colors.transparent : null,
              tints: tints,
            ),
            child: widget.chip(
              // An icon moves between its two colours with the label; at
              // rest the chip colours it itself.
              leading == null ||
                      !widget.tintsLeading ||
                      shown <= 0 ||
                      shown >= 1
                  ? leading
                  : IconTheme.merge(
                      data: IconThemeData(
                        color: AppChoiceChip._mix(
                          scheme.primary,
                          scheme.onSecondaryContainer,
                          shown,
                        ),
                      ),
                      child: leading,
                    ),
            ),
          );
          return face = choiceGroupPill(
            fill: AppChoiceChip._mix(
              widget.quiet,
              scheme.secondaryContainer,
              fill,
            ),
            travelling: scheme.secondaryContainer,
            child: chip,
          );
        },
      ),
    );
  }
}

/// Lets the selection travel between the single-choice [AppChoiceChip]s in
/// [child], as the bottom bar's pill does: one chosen fill moves from the
/// old chip to the new one, stretching on its way, and each label crosses
/// as it passes. Between chips on different lines of a wrap, and under
/// reduced motion, the chips cross-fade in place as they do alone; Mornye
/// and TV are unchanged.
///
/// Put it directly around the `Wrap` or `Row` that holds the chips, inside
/// any scroll view. Chips that toggle on their own (filters) need no group.
/// Other single-choice pills join through [AppChoiceGroupMember].
class AppChoiceChipGroup extends StatefulWidget {
  const AppChoiceChipGroup({super.key, required this.child});

  final Widget child;

  @override
  State<AppChoiceChipGroup> createState() => _AppChoiceChipGroupState();
}

class _AppChoiceChipGroupState extends State<AppChoiceChipGroup>
    with SingleTickerProviderStateMixin {
  late final _group = _ChipGroup(this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _group._end();
  }

  @override
  void dispose() {
    _group.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ChipGroupScope(
    group: _group,
    child: _ChipGroupBox(group: _group, child: widget.child),
  );
}

class _ChipGroupScope extends InheritedWidget {
  const _ChipGroupScope({required this.group, required super.child});

  final _ChipGroup group;

  static _ChipGroup? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ChipGroupScope>()?.group;

  @override
  bool updateShouldNotify(_ChipGroupScope oldWidget) =>
      !identical(group, oldWidget.group);
}

/// The space a group measures its chips in.
class _ChipGroupBox extends SingleChildRenderObjectWidget {
  const _ChipGroupBox({required this.group, super.child});

  final _ChipGroup group;

  @override
  _RenderChipGroupBox createRenderObject(BuildContext context) =>
      _RenderChipGroupBox(group);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderChipGroupBox renderObject,
  ) {
    renderObject.group = group;
  }
}

class _RenderChipGroupBox extends RenderProxyBox {
  _RenderChipGroupBox(this.group);

  _ChipGroup group;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    group.box = this;
  }

  @override
  void detach() {
    if (identical(group.box, this)) group.box = null;
    super.detach();
  }
}

/// One chip of an [AppChoiceChipGroup], found through its pill.
class _ChipEntry {
  _RenderGroupPill? pill;

  /// The chip's drawn pill in [box]'s space, its press included.
  Rect? rectIn(RenderBox? box) {
    final pill = this.pill;
    final chip = pill?.child;
    if (box == null ||
        pill == null ||
        chip == null ||
        !box.attached ||
        !pill.attached ||
        !chip.hasSize) {
      return null;
    }
    return MatrixUtils.transformRect(
      pill.getTransformTo(box),
      Offset.zero & chip.size,
    );
  }
}

/// Whether [a] and [b] sit on one line of a wrap.
bool _sameLine(Rect a, Rect b) =>
    math.min(a.bottom, b.bottom) - math.max(a.top, b.top) >
    math.min(a.height, b.height) / 2;

/// The chips of a group and the chosen fill travelling between them.
class _ChipGroup extends ChangeNotifier {
  _ChipGroup(this._vsync);

  final TickerProvider _vsync;
  RenderBox? box;
  final _entries = <_ChipEntry>{};

  /// The chosen chip, at rest or with the fill on its way to it.
  _ChipEntry? _chosen;

  /// The chip the fill left and where it set out, while it travels.
  _ChipEntry? _from;
  Rect? _fromRect;
  bool _rightward = true;
  Ticker? _ticker;
  Duration _total = Duration.zero;
  double _progress = 0;
  Curve _lead = Curves.linear;
  Curve _trail = Curves.linear;

  // One build's selection changes, settled once that build has run.
  _ChipEntry? _gained;
  _ChipEntry? _lost;
  AppMotionSpec _leadSpec = AppChoiceChip._still;
  AppMotionSpec _trailSpec = AppChoiceChip._still;
  bool _pending = false;

  /// Where a fill already on its way was when the change came.
  Rect? _setOut;

  /// Whether a member already shows the change, so nothing travels.
  bool _stays = false;

  /// The frame the change was built in, so the fill moves on the frame
  /// after it, as the bottom bar's pill does.
  Duration? _changedAt;

  void add(_ChipEntry entry, {required bool selected}) {
    _entries.add(entry);
    if (selected) _chosen ??= entry;
  }

  void remove(_ChipEntry entry) {
    _entries.remove(entry);
    if (identical(_gained, entry)) _gained = null;
    if (identical(_lost, entry)) _lost = null;
    if (identical(_chosen, entry) || identical(_from, entry)) {
      if (identical(_chosen, entry)) _chosen = null;
      // Not while the tree is being taken down.
      scheduleMicrotask(_end);
    }
  }

  void changed(
    _ChipEntry entry, {
    required bool selected,
    required bool travel,
    required AppMotionSpec lead,
    required AppMotionSpec trail,
  }) {
    if (selected) {
      _gained = entry;
    } else {
      _lost = entry;
    }
    _leadSpec = lead;
    _trailSpec = trail;
    if (_pending) {
      _stays |= !travel;
      return;
    }
    _pending = true;
    _stays = !travel;
    // Mid-way, the fill sets out again from where it is.
    _setOut = indicator;
    final scheduler = SchedulerBinding.instance;
    _changedAt = scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks
        ? scheduler.currentFrameTimeStamp
        : null;
    scheduleMicrotask(_settle);
  }

  void _settle() {
    _pending = false;
    if (_disposed) return;
    final gained = _gained;
    final lost = _lost;
    final setOut = _setOut;
    _gained = _lost = null;
    _setOut = null;
    if (gained == null) {
      if (identical(lost, _chosen)) _chosen = null;
      _end();
      return;
    }
    final from = setOut ?? lost?.rectIn(box);
    _chosen = gained;
    final to = gained.rectIn(box);
    final total = _leadSpec.duration > _trailSpec.duration
        ? _leadSpec.duration
        : _trailSpec.duration;
    if (_stays ||
        lost == null ||
        from == null ||
        to == null ||
        total == Duration.zero ||
        !_sameLine(from, to)) {
      _end();
      return;
    }
    double part(Duration duration) =>
        duration.inMicroseconds / total.inMicroseconds;
    _from = lost;
    _fromRect = from;
    _rightward = to.center.dx >= from.center.dx;
    _lead = Interval(0, part(_leadSpec.duration), curve: _leadSpec.curve);
    _trail = Interval(0, part(_trailSpec.duration), curve: _trailSpec.curve);
    _total = total;
    _progress = 0;
    final ticker = _ticker ??= _vsync.createTicker(_tick);
    ticker
      ..stop()
      ..start();
    notifyListeners();
  }

  void _tick(Duration elapsed) {
    final changedAt = _changedAt;
    final run = changedAt == null
        ? elapsed
        : SchedulerBinding.instance.currentFrameTimeStamp - changedAt;
    _progress = (run.inMicroseconds / _total.inMicroseconds).clamp(0.0, 1.0);
    if (_progress >= 1) {
      _end();
    } else {
      notifyListeners();
    }
  }

  void _end() {
    // A group taken down mid-travel still has this queued.
    if (_disposed) return;
    _ticker?.stop();
    if (_from == null) return;
    _from = null;
    _fromRect = null;
    notifyListeners();
  }

  bool get travelling => _from != null;

  bool leaving(_ChipEntry entry) => _from != null && identical(_from, entry);

  bool arriving(_ChipEntry entry) => _from != null && identical(_chosen, entry);

  /// The travelling fill in [box]'s space; null at rest. Its leading edge
  /// moves on the surface spring and its trailing edge on the spatial one,
  /// as the bottom bar's pill does.
  Rect? get indicator {
    final from = _fromRect;
    if (_from == null || from == null) return null;
    final to = _chosen?.rectIn(box);
    if (to == null) return null;
    final lead = _lead.transform(_progress);
    final trail = _trail.transform(_progress);
    return Rect.fromLTRB(
      ui.lerpDouble(from.left, to.left, _rightward ? trail : lead)!,
      ui.lerpDouble(from.top, to.top, lead)!,
      ui.lerpDouble(from.right, to.right, _rightward ? lead : trail)!,
      ui.lerpDouble(from.bottom, to.bottom, lead)!,
    );
  }

  /// How much of [entry]'s width the travelling fill covers.
  double coverage(_ChipEntry entry) {
    final fill = indicator;
    if (fill == null) return 0;
    final own = entry.rectIn(box);
    if (own == null || own.width <= 0 || !_sameLine(own, fill)) return 0;
    final overlap =
        math.min(own.right, fill.right) - math.max(own.left, fill.left);
    return (overlap / own.width).clamp(0.0, 1.0);
  }

  // The pills paint in separate repaint boundaries. Measure their current
  // transforms once, after layout, and share them only for this paint pass.
  ({Rect fill, Map<_ChipEntry, Rect?> rects})? _painting;

  /// [entry]'s share of its line: its pill widened halfway to each
  /// neighbour, so each part of the travelling fill is drawn under the chip
  /// it passes. Neighbours overlap by a hair in the gap, so no seam shows.
  ({Rect fill, Rect cell})? shareOf(_ChipEntry entry) {
    if (!travelling) return null;
    var painting = _painting;
    if (painting == null) {
      final fill = indicator;
      if (fill == null) return null;
      painting = _painting = (
        fill: fill,
        rects: {for (final chip in _entries) chip: chip.rectIn(box)},
      );
      scheduleMicrotask(() => _painting = null);
    }
    final own = painting.rects[entry];
    if (own == null) return null;
    var left = own.left - 1e4;
    var right = own.right + 1e4;
    var top = own.top;
    var bottom = own.bottom;
    for (final rect in painting.rects.values) {
      if (rect == null || identical(rect, own) || !_sameLine(own, rect)) {
        continue;
      }
      top = math.min(top, rect.top);
      bottom = math.max(bottom, rect.bottom);
      if (rect.center.dx < own.center.dx) {
        left = math.max(left, (rect.right + own.left) / 2 - 0.5);
      } else {
        right = math.min(right, (own.right + rect.left) / 2 + 0.5);
      }
    }
    final cell = Rect.fromLTRB(left, top, right, bottom);
    return cell.overlaps(painting.fill)
        ? (fill: painting.fill, cell: cell)
        : null;
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _ticker?.dispose();
    super.dispose();
  }
}

/// Paints a grouped chip's own fill, and its share of the travelling fill,
/// under the chip, which draws no fill of its own. The chip is laid out at
/// its own width, as the package chip draws itself, so the fill fits it.
class _GroupPill extends SingleChildRenderObjectWidget {
  const _GroupPill({
    required this.entry,
    required this.group,
    required this.fill,
    required this.travelling,
    this.shape,
    super.child,
  });

  final _ChipEntry entry;
  final _ChipGroup group;
  final Color fill;
  final Color travelling;

  /// The own fill's shape; null draws a stadium.
  final ShapeBorder? shape;

  @override
  _RenderGroupPill createRenderObject(BuildContext context) =>
      _RenderGroupPill(entry, group, fill, travelling, shape);

  @override
  void updateRenderObject(BuildContext context, _RenderGroupPill renderObject) {
    renderObject
      ..entry = entry
      ..group = group
      ..fill = fill
      ..travelling = travelling
      ..shape = shape;
  }
}

class _RenderGroupPill extends RenderProxyBox {
  _RenderGroupPill(
    this._entry,
    this._group,
    this._fill,
    this._travelling,
    this._shape,
  );

  ShapeBorder? _shape;
  set shape(ShapeBorder? value) {
    if (value == _shape) return;
    _shape = value;
    markNeedsPaint();
  }

  _ChipEntry _entry;
  set entry(_ChipEntry value) {
    if (identical(value, _entry)) return;
    if (identical(_entry.pill, this)) _entry.pill = null;
    _entry = value;
    if (attached) value.pill = this;
  }

  _ChipGroup _group;
  set group(_ChipGroup value) {
    if (identical(value, _group)) return;
    if (attached) {
      _group.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _group = value;
    markNeedsPaint();
  }

  Color _fill;
  set fill(Color value) {
    if (value == _fill) return;
    _fill = value;
    markNeedsPaint();
  }

  Color _travelling;
  set travelling(Color value) {
    if (value == _travelling) return;
    _travelling = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _entry.pill = this;
    _group.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    if (identical(_entry.pill, this)) _entry.pill = null;
    _group.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return constraints.constrain(child.getDryLayout(constraints.loosen()));
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints.loosen(), parentUsesSize: true);
    size = constraints.constrain(child.size);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final canvas = context.canvas;
    final pill = offset & child.size;
    final shape = _shape;
    if (_fill.a > 0 && shape != null) {
      canvas.drawPath(shape.getOuterPath(pill), Paint()..color = _fill);
    } else if (_fill.a > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(pill, Radius.circular(pill.shortestSide / 2)),
        Paint()..color = _fill,
      );
    }
    final box = _group.box;
    final share = _group.shareOf(_entry);
    if (share != null && box != null) {
      final toLocal = Matrix4.tryInvert(getTransformTo(box));
      if (toLocal != null) {
        // Drawn in the group's space, so the fill is one shape across
        // chips whatever each chip's press.
        canvas
          ..save()
          ..translate(offset.dx, offset.dy)
          ..transform(toLocal.storage)
          ..clipRect(share.cell)
          ..drawRRect(
            RRect.fromRectAndRadius(
              share.fill,
              Radius.circular(share.fill.shortestSide / 2),
            ),
            Paint()..color = _travelling,
          )
          ..restore();
      }
    }
    context.paintChild(child, offset);
  }
}

/// A small round status mark for [AppChoiceChip.leading], such as whether a
/// service answers; the caller names the state in [tooltip].
class AppChoiceChipDot extends StatelessWidget {
  const AppChoiceChipDot({super.key, required this.color, this.tooltip});

  final Color color;

  /// What the dot means, shown on a long press and read by screen readers.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final dot = SizedBox.square(
      dimension: 8,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
    final message = tooltip;
    return message == null ? dot : Tooltip(message: message, child: dot);
  }
}

/// Takes taps in a band around a chip smaller than [minExtent], without
/// laying out larger, so a 32 dp chip in a wrap is as easy to hit as 48 dp.
class _TapBand extends SingleChildRenderObjectWidget {
  const _TapBand({required this.minExtent, required super.child});

  final double minExtent;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTapBand(minExtent);

  @override
  void updateRenderObject(BuildContext context, _RenderTapBand renderObject) {
    renderObject.minExtent = minExtent;
  }
}

class _RenderTapBand extends RenderProxyBox {
  _RenderTapBand(this.minExtent);

  double minExtent;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) {
      return super.hitTest(result, position: position);
    }
    final child = this.child;
    final dx = math.max(0.0, (minExtent - size.width) / 2);
    final dy = math.max(0.0, (minExtent - size.height) / 2);
    final band = Rect.fromLTRB(-dx, -dy, size.width + dx, size.height + dy);
    if (child == null || !band.contains(position) || !_nearest(position)) {
      return false;
    }
    // The chip takes the tap at its nearest point, as if pressed there.
    final inside = Offset(
      position.dx.clamp(0.0, size.width - 0.01),
      position.dy.clamp(0.0, size.height - 0.01),
    );
    return result.addWithRawTransform(
      transform: MatrixUtils.forceToPoint(inside),
      position: inside,
      hitTest: (result, _) => child.hitTest(result, position: inside),
    );
  }

  /// Whether no neighbour holds [position] or lies nearer to it, so two
  /// chips a few dp apart split the space between them.
  bool _nearest(Offset position) {
    RenderBox own = this;
    for (
      var up = own.parent;
      up is RenderProxyBox && up.size == own.size;
      up = own.parent
    ) {
      own = up;
    }
    final parent = own.parent;
    final ownData = own.parentData;
    if (parent
            is! ContainerRenderObjectMixin<
              RenderBox,
              ContainerBoxParentData<RenderBox>
            > ||
        ownData is! BoxParentData) {
      return true;
    }
    final point = position + ownData.offset;
    final ownRect = ownData.offset & own.size;
    final ownDistance = _distance(ownRect, point);
    for (
      var sibling = parent.firstChild;
      sibling != null;
      sibling = parent.childAfter(sibling)
    ) {
      if (identical(sibling, own) || !sibling.hasSize) continue;
      final data = sibling.parentData! as BoxParentData;
      if (_distance(data.offset & sibling.size, point) <= ownDistance) {
        return false;
      }
    }
    return true;
  }

  static double _distance(Rect rect, Offset point) {
    final dx = math.max(
      0.0,
      math.max(rect.left - point.dx, point.dx - rect.right),
    );
    final dy = math.max(
      0.0,
      math.max(rect.top - point.dy, point.dy - rect.bottom),
    );
    return math.sqrt(dx * dx + dy * dy);
  }
}
