import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show
        M3EButtonGroup,
        M3EButtonGroupAction,
        M3EButtonGroupType,
        M3EButtonSize,
        M3EButtonStyle,
        M3EMotion;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_choice_chip.dart'
    show AppChoiceChipGroup, AppChoiceGroupMember, AppChoiceGroupRole;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout, materialWideLayout;

/// A switch between the views of a Library page, such as Albums | Singles:
/// a connected button group across a Material phone, pills on a Material
/// tablet or computer, a Mornye segmented control on Mornye, or a segmented
/// button where Material expressive components are off.
class LibraryViewToggle extends StatelessWidget {
  const LibraryViewToggle({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    if (materialWideLayout(context)) {
      // A wide page's views are pills sized to their labels, as the
      // Library's pages above them; the chosen fill travels between them.
      return AppChoiceChipGroup(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, label) in labels.indexed)
              LibraryPill(
                label: label,
                selection: index == selected ? 1 : 0,
                selected: index == selected,
                onTap: () {
                  if (index != selected) onChanged(index);
                },
              ),
          ],
        ),
      );
    }
    if (context.isMornye) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final control = MornyeSegmentedControl(
            labels: labels,
            selectedIndex: selected,
            onChanged: onChanged,
            samplesBackdrop: false,
            compact: isDesktopPlatform,
          );
          if (constraints.hasBoundedWidth) return control;
          final textStyle = isDesktopPlatform
              ? Theme.of(context).textTheme.bodyMedium
              : Theme.of(context).textTheme.labelLarge;
          final scaler = MediaQuery.textScalerOf(context);
          var widest = 0.0;
          for (final label in labels) {
            final painter = TextPainter(
              text: TextSpan(text: label, style: textStyle),
              textDirection: Directionality.of(context),
              textScaler: scaler,
              maxLines: 1,
            )..layout();
            if (painter.width > widest) widest = painter.width;
            painter.dispose();
          }
          final segmentWidth = (widest + (isDesktopPlatform ? 24 : 28)).clamp(
            isDesktopPlatform ? 64.0 : 72.0,
            180.0,
          );
          return SizedBox(
            width: segmentWidth * labels.length + 8,
            child: control,
          );
        },
      );
    }
    if (materialExpressiveEnabled(context)) {
      return MaterialExpressiveScope(
        skipAutofocus: true,
        child: M3EButtonGroup(
          type: M3EButtonGroupType.connected,
          style: M3EButtonStyle.filled,
          // Connected segments get no inflated target; keep 48 dp.
          size: M3EButtonSize.sm.copyWith(height: 48),
          selectedIndex: selected,
          selectionRequired: true,
          onSelectedIndexChanged: (index) {
            if (index != null) onChanged(index);
          },
          actions: [
            for (final label in labels)
              M3EButtonGroupAction(label: Text(label)),
          ],
        ),
      );
    }
    return SegmentedButton<int>(
      showSelectedIcon: false,
      segments: [
        for (final (index, label) in labels.indexed)
          ButtonSegment(value: index, label: Text(label)),
      ],
      selected: {selected},
      onSelectionChanged: (value) => onChanged(value.first),
    );
  }
}

/// A Material choice pill: 36dp tall inside a 48dp target, a quiet
/// stadium at rest and `secondaryContainer` with its label colour when
/// chosen. [selection] eases between the two, so pills bound to a
/// pager follow its swipe, and a jump between pages crossfades on the
/// effects spring; in an `AppChoiceChipGroup` the chosen fill travels to
/// the new pill instead. It carries 4dp of the gap to its neighbours on
/// each side.
class LibraryPill extends StatefulWidget {
  const LibraryPill({
    super.key,
    required this.label,
    required this.selection,
    required this.selected,
    required this.onTap,
    this.count,
  });

  final String label;

  /// Shown after the label in a quieter tone, unless null or zero.
  final int? count;

  /// 0 at rest to 1 chosen.
  final double selection;

  /// Whether a screen reader hears it as chosen.
  final bool selected;
  final VoidCallback onTap;

  @override
  State<LibraryPill> createState() => _LibraryPillState();
}

class _LibraryPillState extends State<LibraryPill>
    with SingleTickerProviderStateMixin, AppChoiceGroupMember<LibraryPill> {
  /// A step past this in one frame is a jump: even a fling moves less.
  static const _jump = 0.5;
  static final _spring = M3EMotion.effectsDefault.toDescription();
  static const _tolerance = Tolerance(distance: 0.01, velocity: 0.1);

  /// Made on the first jump; a swipe's steps never need it.
  AnimationController? _ease;
  bool _easing = false;

  /// The fill an arriving pill holds until the travelling fill covers it.
  double _held = 0;

  double get _shown =>
      _easing ? _ease!.value.clamp(0.0, 1.0) : widget.selection;

  // A swipe updates every pill, but only the ones it touches change colour.
  Widget? _face;
  double? _lastFill;
  double? _lastLabel;

  // A reused face still calls the latest handler from its parent.
  void _tap() => widget.onTap();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _face = null;
    if (_easing && MediaQuery.disableAnimationsOf(context)) {
      _ease?.stop();
      _easing = false;
    }
  }

  @override
  bool get choiceSelected => widget.selected;

  // A pill that followed a swipe already shows its new state.
  @override
  bool choiceTravels(LibraryPill oldWidget) {
    final shown = _easing ? _ease!.value : oldWidget.selection;
    return widget.selected ? shown <= 0.25 : shown >= 0.75;
  }

  @override
  void didChangeChoiceGroup(AppChoiceGroupRole previous) {
    // The pill rebuilds with the group, so no setState here.
    if (choiceGroupRole == AppChoiceGroupRole.own) return;
    // The travelling fill shows the move; the pill's own ease stops.
    _held = choiceGroupRole == AppChoiceGroupRole.arriving ? _shown : 0;
    _ease?.stop();
    _easing = false;
  }

  @override
  void didUpdateWidget(LibraryPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.label != oldWidget.label ||
        widget.count != oldWidget.count ||
        widget.selected != oldWidget.selected) {
      _face = null;
    }
    final target = widget.selection;
    if (target == oldWidget.selection) return;
    final shown = _easing ? _ease!.value : oldWidget.selection;
    final moves =
        materialRefreshedLayout(context) &&
        !MediaQuery.disableAnimationsOf(context);
    if (!moves || (!_easing && (target - shown).abs() <= _jump)) {
      _ease?.stop();
      _easing = false;
      return;
    }
    final ease = _ease ??= AnimationController.unbounded(vsync: this)
      ..addListener(() => setState(() {}));
    final velocity = _easing ? ease.velocity : 0.0;
    _easing = true;
    ease
        .animateWith(
          SpringSimulation(
            MotionPace.spring(_spring),
            shown,
            target,
            velocity,
            tolerance: _tolerance,
          ),
        )
        .then((_) {
          if (mounted) setState(() => _easing = false);
        });
  }

  @override
  void dispose() {
    _ease?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final corners = context.tokens.borderRadiusCover;
    final group = choiceGroup;
    if (group == null) return _build(theme, corners);
    return ListenableBuilder(
      listenable: group,
      builder: (context, _) => _build(theme, corners),
    );
  }

  Widget _build(ThemeData theme, BorderRadius corners) {
    final colors = theme.colorScheme;
    final grouped = choiceGroup != null;
    // While a chosen fill travels, it alone shows the choice.
    final selection = !choiceGroupTravelling
        ? _shown
        : choiceGroupRole == AppChoiceGroupRole.arriving
        ? _held
        : 0.0;
    // A label takes the chosen colour as the travelling fill covers it.
    final shown = grouped
        ? math.max(selection, choiceGroupCoverage)
        : selection;
    final face = _face;
    if (face != null && _lastFill == selection && _lastLabel == shown) {
      return face;
    }
    _lastFill = selection;
    _lastLabel = shown;
    const shape = StadiumBorder();
    final labelColor = Color.lerp(
      colors.onSurfaceVariant,
      colors.onSecondaryContainer,
      shown,
    )!;
    final fill = Color.lerp(
      colors.surfaceContainerLow,
      colors.secondaryContainer,
      selection,
    )!;
    final count = widget.count;
    final labelStyle = theme.textTheme.labelLarge?.copyWith(color: labelColor);
    final text = count == null || count == 0
        ? Text(widget.label, maxLines: 1, style: labelStyle)
        : Text.rich(
            TextSpan(
              text: widget.label,
              children: [
                // Lighter and dimmer than the label, still 4.5:1.
                TextSpan(
                  text: '  $count',
                  style: TextStyle(
                    fontWeight: FontWeight.w400,
                    color: labelColor.withValues(alpha: 0.86),
                  ),
                ),
              ],
            ),
            maxLines: 1,
            style: labelStyle,
          );
    return _face = MergeSemantics(
      child: Semantics(
        selected: widget.selected,
        button: true,
        inMutuallyExclusiveGroup: true,
        // The gaps and the bands above and below the pill take its taps,
        // so the whole 48dp row answers.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _tap,
          excludeFromSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            // Pressed, its ends square off a little, as a pressed button's.
            child: ExpressivePressable(
              color: grouped ? null : fill,
              // In a group the pill paints its fill itself, under the
              // travelling one.
              underlay: grouped
                  ? (shape, surface) => choiceGroupPill(
                      fill: fill,
                      travelling: colors.secondaryContainer,
                      shape: shape,
                      child: surface,
                    )
                  : null,
              // Its splash would wash the arriving fill pale; the press
              // still shows in its give.
              splashFactory: grouped ? NoSplash.splashFactory : null,
              shape: shape,
              pressedShape: RoundedRectangleBorder(borderRadius: corners),
              onTap: _tap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                // Sized to its label in a Wrap too, not to the room offered.
                child: Align(widthFactor: 1, child: text),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
