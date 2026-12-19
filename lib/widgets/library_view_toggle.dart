import 'package:material_3_expressive/material_3_expressive.dart'
    show
        M3EButtonGroup,
        M3EButtonGroupAction,
        M3EButtonGroupType,
        M3EButtonSize,
        M3EButtonStyle;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/track_card.dart' show materialPhoneLayout;

/// A switch between the views of a Library page, such as Albums | Singles:
/// a connected button group on Material, a Mornye segmented control on Mornye,
/// or a segmented button where Material expressive components are off.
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
    if (materialPhoneLayout(context)) {
      // A phone's views are pills, as the Library's pages above them.
      return Row(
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

/// A Material phone's choice pill: 36dp tall inside a 48dp target, a quiet
/// stadium at rest and the inverse pill (fill `onSurface`, label `surface`)
/// when chosen. [selection] eases between the two, so pills bound to a
/// pager follow its swipe. It carries 4dp of the gap to its neighbours on
/// each side.
class LibraryPill extends StatelessWidget {
  const LibraryPill({
    super.key,
    required this.label,
    required this.selection,
    required this.selected,
    required this.onTap,
  });

  final String label;

  /// 0 at rest to 1 chosen.
  final double selection;

  /// Whether a screen reader hears it as chosen.
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const shape = StadiumBorder();
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        button: true,
        inMutuallyExclusiveGroup: true,
        // The gaps and the bands above and below the pill take its taps,
        // so the whole 48dp row answers.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          excludeFromSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            // Pressed, its ends square off a little, as a pressed button's.
            child: ExpressivePressable(
              color: Color.lerp(
                colors.surfaceContainerLow,
                colors.onSurface,
                selection,
              ),
              shape: shape,
              pressedShape: RoundedRectangleBorder(
                borderRadius: context.tokens.borderRadiusCover,
              ),
              onTap: onTap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.center,
                child: Text(
                  label,
                  maxLines: 1,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: Color.lerp(
                      colors.onSurfaceVariant,
                      colors.surface,
                      selection,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
