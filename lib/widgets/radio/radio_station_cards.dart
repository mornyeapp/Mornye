import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/cover_caption.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_row_grid.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart'
    show DesktopCoverHover;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/radio/radio_station_tile.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/track_card.dart' show materialTileCoverRadius;

const _presetGap = 8.0;
const _presetArt = 44.0;
const _presetMinWidth = 168.0;

/// Narrower than this, a preset's name breaks inside a word, so a row too
/// tight for two takes one.
const _presetNarrowWidth = 150.0;

double _presetHeight(BuildContext context) =>
    math.max(_presetArt, MediaQuery.textScalerOf(context).scale(40)) + 16;

BorderRadius _presetRadius(BuildContext context) =>
    BorderRadius.circular(context.isMornye ? 12 : 16);

Color _presetFill(BuildContext context) => context.isMornye
    ? MornyeTheme.controlFill(context)
    : settingsGroupColor(context);

SliverGridDelegate _presetDelegate(BuildContext context, double width) =>
    SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: width < 2 * _presetNarrowWidth + _presetGap
          ? 1
          : ((width + _presetGap) / (_presetMinWidth + _presetGap))
                .floor()
                .clamp(2, 6),
      mainAxisSpacing: _presetGap,
      crossAxisSpacing: _presetGap,
      mainAxisExtent: _presetHeight(context),
    );

/// The saved stations as preset buttons: a tap tunes in. A null [stations]
/// draws the buttons loading.
class RadioPresetGrid extends StatelessWidget {
  const RadioPresetGrid({super.key, required this.stations, this.inset = 16});

  final List<RadioStation>? stations;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final stations = this.stations;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      sliver: SliverLayoutInfoBuilder<double>(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, width) => SliverGrid.builder(
          gridDelegate: _presetDelegate(context, width),
          itemCount: stations?.length ?? 4,
          itemBuilder: (context, index) => stations == null
              ? const _PresetSkeleton()
              : RadioPresetTile(
                  key: ValueKey(stations[index].id),
                  station: stations[index],
                  among: stations,
                ),
        ),
      ),
    );
  }
}

/// One saved station as a button: its icon and name, lit while on air.
class RadioPresetTile extends ConsumerWidget {
  const RadioPresetTile({
    super.key,
    required this.station,
    required this.among,
  });

  final RadioStation station;
  final List<RadioStation> among;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mornye = context.isMornye;
    final playback = ref.watch(radioStationPlaybackProvider(station.id));
    final current = playback.isCurrent;
    final fill = !current
        ? _presetFill(context)
        : mornye
        ? colors.primary.withValues(alpha: 0.14)
        : colors.secondaryContainer;
    final foreground = !current
        ? colors.onSurface
        : mornye
        ? colors.primary
        : colors.onSecondaryContainer;
    void menu(Offset position) =>
        showRadioStationMenu(context, ref, station, position: position);
    void tap() => playOrToggleRadioStation(
      context,
      ref,
      station,
      among: among,
      current: current,
    );
    void hold() => menu(contextMenuOriginOf(context) ?? Offset.zero);
    Widget content(Color foreground) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 12, 8),
      child: Row(
        children: [
          RadioStationArtwork(station: station, size: _presetArt),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              station.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (current) ...[
            const SizedBox(width: 8),
            NowPlayingIndicator(playing: playback.isPlaying, color: foreground),
          ],
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: current,
      label: station.name,
      excludeSemantics: true,
      child: _StationMenuRegion(
        menu: menu,
        child: materialRefreshedLayout(context)
            ? _PresetSurface(
                current: current,
                onTap: tap,
                onLongPress: hold,
                builder: content,
              )
            : Material(
                color: fill,
                borderRadius: _presetRadius(context),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: tap,
                  onLongPress: hold,
                  child: content(foreground),
                ),
              ),
      ),
    );
  }
}

/// A preset in the refreshed Material look: it gives under a press as the
/// shelf tiles do, and eases into and out of its on-air fill.
class _PresetSurface extends StatelessWidget {
  const _PresetSurface({
    required this.current,
    required this.onTap,
    required this.onLongPress,
    required this.builder,
  });

  final bool current;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final Widget Function(Color foreground) builder;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ease = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: current ? 1 : 0),
      duration: ease.duration,
      curve: ease.curve,
      builder: (context, lit, _) => ExpressivePressable(
        color: Color.lerp(_presetFill(context), colors.secondaryContainer, lit),
        shape: RoundedRectangleBorder(borderRadius: _presetRadius(context)),
        onTap: onTap,
        onLongPress: onLongPress,
        child: builder(
          Color.lerp(colors.onSurface, colors.onSecondaryContainer, lit)!,
        ),
      ),
    );
  }
}

class _PresetSkeleton extends StatelessWidget {
  const _PresetSkeleton();

  @override
  Widget build(BuildContext context) {
    final fill = _presetFill(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: _presetRadius(context),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 12, 8),
        child: ShimmerLoading(
          surface: fill,
          child: Row(
            children: [
              SkeletonBox(
                width: _presetArt,
                height: _presetArt,
                borderRadius: context.tokens.radiusThumb,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: SkeletonBox(
                  width: double.infinity,
                  height: 14,
                  borderRadius: 4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The side of a station card in a shelf. A Mornye computer takes the
/// reference app's 204pt station tiles, 20 apart; Material Home's 148 on a
/// phone or a tablet and 168 on a computer.
double radioCardSize(BuildContext context) => isDesktopPlatform
    ? (context.isMornye ? 204 : 168)
    : context.isMornye
    ? 160
    : materialRefreshedLayout(context)
    ? 148
    : 128;

double _cardGap(BuildContext context) => !context.isMornye
    ? 12
    : isDesktopPlatform
    ? 20
    : 16;

BorderRadius _cardRadius(BuildContext context) => BorderRadius.circular(
  materialRefreshedLayout(context)
      ? materialTileCoverRadius
      : !context.isMornye
      ? context.tokens.radiusCover
      : isDesktopPlatform
      ? 6
      : 10,
);

/// Stations side by side as cards. A null [stations] draws them loading.
class RadioStationShelf extends StatelessWidget {
  const RadioStationShelf({
    super.key,
    required this.storageId,
    required this.stations,
    required this.inset,
    this.inRecents = false,
  });

  /// Names the shelf's saved scroll offset, apart from the page's own.
  final String storageId;
  final List<RadioStation>? stations;
  final double inset;

  /// The cards are of Recently played, so their menu can take one out.
  final bool inRecents;

  @override
  Widget build(BuildContext context) {
    final stations = this.stations;
    final size = radioCardSize(context);
    final gap = _cardGap(context);
    final height = size + MediaQuery.textScalerOf(context).scale(52);
    if (stations == null) {
      return SizedBox(
        height: height,
        child: ShimmerLoading(
          child: ListView.separated(
            physics: const NeverScrollableScrollPhysics(),
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: inset),
            itemCount: 6,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (context, _) => _CardSkeleton(size: size),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: DesktopScrollArrows(
        builder: (context, controller) => ListView.separated(
          key: PageStorageKey('radio-shelf:$storageId'),
          controller: controller,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: inset),
          itemCount: stations.length,
          separatorBuilder: (_, _) => SizedBox(width: gap),
          itemBuilder: (context, index) => RadioStationCard(
            key: ValueKey(stations[index].id),
            station: stations[index],
            among: stations,
            size: size,
            inRecents: inRecents,
          ),
        ),
      ),
    );
  }
}

/// One station of a shelf: its icon, its name and where it broadcasts from.
class RadioStationCard extends ConsumerWidget {
  const RadioStationCard({
    super.key,
    required this.station,
    required this.among,
    required this.size,
    this.inRecents = false,
  });

  final RadioStation station;
  final List<RadioStation> among;
  final double size;
  final bool inRecents;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final playback = ref.watch(radioStationPlaybackProvider(station.id));
    final current = playback.isCurrent;
    // Where it broadcasts from, else what it plays.
    final about = station.country.isNotEmpty
        ? station.country
        : radioTagLabel(station.tags.firstOrNull ?? '');
    final subtitle = about.isEmpty ? context.l10n.libraryLiveRadio : about;
    final radius = _cardRadius(context);
    void menu(Offset position) => showRadioStationMenu(
      context,
      ref,
      station,
      position: position,
      inRecents: inRecents,
    );
    return Semantics(
      button: true,
      selected: current,
      label: '${station.name}, $subtitle',
      excludeSemantics: true,
      child: _StationMenuRegion(
        menu: menu,
        child: PhonePressable(
          builder: (_, pressed) => ShelfTileInk(
            onHighlightChanged: pressed,
            borderRadius: radius,
            onTap: () => playOrToggleRadioStation(
              context,
              ref,
              station,
              among: among,
              current: current,
            ),
            onLongPress: () =>
                menu(contextMenuOriginOf(context) ?? Offset.zero),
            child: SizedBox(
              width: size,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    children: [
                      RadioStationArtwork(
                        station: station,
                        size: size,
                        borderRadius: radius,
                      ),
                      // A Material computer's pointer finds Play over the
                      // cover, as on Home's shelves.
                      if (materialWideLayout(context) && !current)
                        DesktopCoverHover(
                          borderRadius: radius,
                          playTooltip: context.l10n.tooltipPlay,
                          onPlay: () => playOrToggleRadioStation(
                            context,
                            ref,
                            station,
                            among: among,
                            current: current,
                          ),
                        ),
                      if (current)
                        PositionedDirectional(
                          start: 8,
                          bottom: 8,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.surface.withValues(alpha: 0.9),
                              shape: BoxShape.circle,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: NowPlayingIndicator(
                                playing: playback.isPlaying,
                                color: colors.primary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SizedBox(height: coverCaptionGap(context)),
                  Text(
                    station.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: coverCaptionStyle(
                      context,
                      materialRefreshedLayout(context)
                          // Home's phone caption.
                          ? theme.textTheme.bodyMedium?.copyWith(
                              color: current
                                  ? colors.primary
                                  : colors.onSurface,
                              fontWeight: FontWeight.w600,
                            )
                          : theme.textTheme.labelLarge?.copyWith(
                              color: current
                                  ? colors.primary
                                  : colors.onSurface,
                              // Small regular type under a cover in Mornye, as
                              // on Home.
                              fontSize: context.isMornye ? 13 : null,
                              fontWeight: current
                                  ? FontWeight.w600
                                  : context.isMornye
                                  ? FontWeight.w400
                                  : null,
                            ),
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: coverCaptionStyle(
                      context,
                      theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stations in three rows that scroll sideways, as the reference app sets
/// its episode lists on a desktop. A null [stations] draws them loading.
class RadioStationGrid extends StatelessWidget {
  const RadioStationGrid({
    super.key,
    required this.storageId,
    required this.stations,
    required this.inset,
  });

  /// Names the grid's saved scroll offset, apart from the page's own.
  final String storageId;
  final List<RadioStation>? stations;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final stations = this.stations;
    return DesktopRowGrid(
      storageId: 'radio:$storageId',
      inset: inset,
      itemCount: stations?.length,
      itemBuilder: (context, index) => RadioStationGridCell(
        key: ValueKey(stations![index].id),
        station: stations[index],
        among: stations,
      ),
    );
  }
}

/// One station of a [RadioStationGrid]: its icon, its genres over its name,
/// where it is from and how it streams, and a More button for its menu.
class RadioStationGridCell extends ConsumerWidget {
  const RadioStationGridCell({
    super.key,
    required this.station,
    required this.among,
  });

  final RadioStation station;
  final List<RadioStation> among;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(radioStationPlaybackProvider(station.id));
    final current = playback.isCurrent;
    final genres = station.tags.take(2).map(radioTagLabel).join(', ');
    final country = station.country.isNotEmpty
        ? station.country
        : station.countryCode;
    final caption = genres.isNotEmpty ? genres : country;
    final quality = [
      if (station.codec.isNotEmpty) station.codec,
      if (station.bitrate > 0) context.l10n.radioBitrate(station.bitrate),
    ].join(' ');
    final rest = [
      if (genres.isNotEmpty && country.isNotEmpty) country,
      if (quality.isNotEmpty) quality,
    ];
    final details = rest.isNotEmpty
        ? rest.join(' · ')
        : caption.isEmpty
        ? RadioStation.streamUri(station.streamUrl)?.host ?? ''
        : '';
    return DesktopRowGridCell(
      art: RadioStationArtwork(
        station: station,
        size: DesktopRowGrid.art,
        borderRadius: BorderRadius.circular(6),
      ),
      caption: caption,
      title: station.name,
      details: details,
      current: current,
      playing: playback.isPlaying,
      onTap: () => playOrToggleRadioStation(
        context,
        ref,
        station,
        among: among,
        current: current,
      ),
      onMenu: (position) =>
          showRadioStationMenu(context, ref, station, position: position),
    );
  }
}

/// Opens a station's menu on a right-click: on a computer through the shared
/// region, so Mornye opens it on the press and the menu key works, elsewhere
/// on the click's release.
class _StationMenuRegion extends StatelessWidget {
  const _StationMenuRegion({required this.menu, required this.child});

  final ValueChanged<Offset> menu;
  final Widget child;

  @override
  Widget build(BuildContext context) => isDesktopPlatform
      ? DesktopContextMenuRegion(onContextMenu: menu, child: child)
      : GestureDetector(
          onSecondaryTapUp: (details) => menu(details.globalPosition),
          child: child,
        );
}

class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SkeletonBox(
          width: size,
          height: size,
          borderRadius: _cardRadius(context).topLeft.x,
        ),
        const SizedBox(height: 10),
        SkeletonBox(width: size * 0.8, height: 12, borderRadius: 4),
        const SizedBox(height: 6),
        SkeletonBox(width: size * 0.5, height: 10, borderRadius: 4),
      ],
    ),
  );
}
