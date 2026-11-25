import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

/// Where a page's tiles and chips start, in line with its rows.
double browseTileInset(BuildContext context) =>
    context.isMornye ? 20 : context.tokens.gapLg;

/// Single-choice filter chips in one row that scrolls, with [leading] before
/// them. Desktop wraps the chips, since a mouse cannot swipe a clipped row.
class ChoiceChipRow extends StatelessWidget {
  const ChoiceChipRow({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    required this.inset,
    this.leading,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  /// The space before the first chip and after the last one.
  final double inset;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    final chips = [
      ?leading,
      for (final (index, label) in labels.indexed)
        mornye
            ? MornyeFilterChip(
                label: label,
                selected: index == selected,
                onTap: () => onSelected(index),
              )
            : AppChoiceChip(
                label: Text(label),
                selected: index == selected,
                singleChoice: true,
                onSelected: (_) => onSelected(index),
              ),
    ];
    // The chips never overlap, so their glass shares one backdrop read.
    return GlassBackdropGroup(
      child: isDesktopPlatform
          ? Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: chips,
              ),
            )
          : SingleChildScrollView(
              // Its own slot, or it would restore the page's scroll offset.
              key: const PageStorageKey('choice-chip-row'),
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Row(spacing: 8, children: chips),
            ),
    );
  }
}

/// Labeled tiles in a grid sliver, one per genre or category to open.
class BrowseTileGrid extends StatelessWidget {
  const BrowseTileGrid({
    super.key,
    required this.labels,
    required this.onOpen,
    required this.inset,
    this.minTileWidth = 150,
  });

  final List<String> labels;
  final ValueChanged<int> onOpen;
  final double inset;

  /// The narrowest a tile gets: short labels fit three across a phone.
  final double minTileWidth;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mornye = context.isMornye;
    final fill = mornye
        ? MornyeTheme.controlFill(context)
        : settingsGroupColor(context);
    final radius = BorderRadius.circular(mornye ? 12 : 16);
    final height = MediaQuery.textScalerOf(context).scale(20) + 32;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      sliver: SliverLayoutInfoBuilder<double>(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, width) {
          final columns = ((width + _gap) / (minTileWidth + _gap))
              .floor()
              .clamp(2, 8);
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: _gap,
              crossAxisSpacing: _gap,
              mainAxisExtent: height,
            ),
            itemCount: labels.length,
            itemBuilder: (context, index) => Material(
              color: fill,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onOpen(index),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      labels[index],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
