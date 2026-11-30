import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/radio/radio_station_tile.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

const _presetGap = 8.0;
const _presetArt = 44.0;
const _presetMinWidth = 168.0;

double _presetHeight(BuildContext context) =>
    math.max(_presetArt, MediaQuery.textScalerOf(context).scale(40)) + 16;

BorderRadius _presetRadius(BuildContext context) =>
    BorderRadius.circular(context.isMornye ? 12 : 16);

Color _presetFill(BuildContext context) => context.isMornye
    ? MornyeTheme.controlFill(context)
    : settingsGroupColor(context);

SliverGridDelegate _presetDelegate(BuildContext context, double width) =>
    SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: ((width + _presetGap) / (_presetMinWidth + _presetGap))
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
    return Semantics(
      button: true,
      selected: current,
      label: station.name,
      excludeSemantics: true,
      child: _StationMenuRegion(
        menu: menu,
        child: Material(
          color: fill,
          borderRadius: _presetRadius(context),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => playOrToggleRadioStation(
              context,
              ref,
              station,
              among: among,
              current: current,
            ),
            onLongPress: () =>
                menu(contextMenuOriginOf(context) ?? Offset.zero),
            child: Padding(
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
                    NowPlayingIndicator(
                      playing: playback.isPlaying,
                      color: foreground,
                    ),
                  ],
                ],
              ),
            ),
          ),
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
/// reference app's 204pt station tiles, 20 apart.
double radioCardSize(BuildContext context) => isDesktopPlatform
    ? (context.isMornye ? 204 : 168)
    : (context.isMornye ? 160 : 128);

double _cardGap(BuildContext context) => !context.isMornye
    ? 12
    : isDesktopPlatform
    ? 20
    : 16;

BorderRadius _cardRadius(BuildContext context) => BorderRadius.circular(
  !context.isMornye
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
        child: InkWell(
          borderRadius: radius,
          onTap: () => playOrToggleRadioStation(
            context,
            ref,
            station,
            among: among,
            current: current,
          ),
          onLongPress: () => menu(contextMenuOriginOf(context) ?? Offset.zero),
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
                const SizedBox(height: 8),
                Text(
                  station.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: current ? colors.primary : colors.onSurface,
                    // Small regular type under a cover in Mornye, as on Home.
                    fontSize: context.isMornye ? 13 : null,
                    fontWeight: current
                        ? FontWeight.w600
                        : context.isMornye
                        ? FontWeight.w400
                        : null,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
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

/// Stations in three rows that scroll sideways, as the reference app sets
/// its episode lists on a desktop. A null [stations] draws them loading.
class RadioStationGrid extends StatelessWidget {
  const RadioStationGrid({
    super.key,
    required this.storageId,
    required this.stations,
    required this.inset,
  });

  static const rows = 3;
  static const _art = 102.0;
  static const _rowGap = 16.0;
  static const _width = 340.0;
  static const _columnGap = 34.0;

  /// Names the grid's saved scroll offset, apart from the page's own.
  final String storageId;
  final List<RadioStation>? stations;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final stations = this.stations;
    const height = rows * _art + (rows - 1) * _rowGap;
    Widget column(int start, Widget Function(int index) cell) => SizedBox(
      width: _width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var row = 0; row < rows; row++) ...[
            if (row > 0) const SizedBox(height: _rowGap),
            if (stations == null || start + row < stations.length)
              cell(start + row),
          ],
        ],
      ),
    );
    if (stations == null) {
      return SizedBox(
        height: height,
        child: ShimmerLoading(
          child: ListView.separated(
            physics: const NeverScrollableScrollPhysics(),
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: inset),
            itemCount: 4,
            separatorBuilder: (_, _) => const SizedBox(width: _columnGap),
            itemBuilder: (context, index) =>
                column(index * rows, (_) => const _GridCellSkeleton()),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: DesktopScrollArrows(
        builder: (context, controller) => ListView.separated(
          key: PageStorageKey('radio-grid:$storageId'),
          controller: controller,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: inset),
          itemCount: (stations.length / rows).ceil(),
          separatorBuilder: (_, _) => const SizedBox(width: _columnGap),
          itemBuilder: (context, index) => column(
            index * rows,
            (at) => RadioStationGridCell(
              key: ValueKey(stations[at].id),
              station: stations[at],
              among: stations,
            ),
          ),
        ),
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
    final family = theme.textTheme.bodyMedium?.fontFamily;
    void menu(Offset position) =>
        showRadioStationMenu(context, ref, station, position: position);
    return Semantics(
      button: true,
      selected: current,
      label: [
        station.name,
        caption,
        details,
      ].where((s) => s.isNotEmpty).join(', '),
      child: _StationMenuRegion(
        menu: menu,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => playOrToggleRadioStation(
            context,
            ref,
            station,
            among: among,
            current: current,
          ),
          onLongPress: () => menu(contextMenuOriginOf(context) ?? Offset.zero),
          child: SizedBox(
            height: RadioStationGrid._art,
            child: Row(
              children: [
                Stack(
                  children: [
                    RadioStationArtwork(
                      station: station,
                      size: RadioStationGrid._art,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    if (current)
                      PositionedDirectional(
                        start: 6,
                        bottom: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.surface.withValues(alpha: 0.9),
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: NowPlayingIndicator(
                              playing: playback.isPlaying,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (caption.isNotEmpty)
                        Text(
                          caption.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: family,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      Text(
                        station.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: family,
                          fontSize: 13,
                          color: current ? colors.primary : colors.onSurface,
                        ),
                      ),
                      if (details.isNotEmpty)
                        Text(
                          details,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: family,
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Builder(
                  builder: (button) => CompactMenuPress(
                    onOpen: () => menu(
                      contextMenuPositionBelow(button) ??
                          contextMenuOriginOf(button) ??
                          Offset.zero,
                    ),
                    builder: (context, onPressed) => SizedBox.square(
                      dimension: 28,
                      child: IconButton(
                        onPressed: onPressed,
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).showMenuTooltip,
                        padding: EdgeInsets.zero,
                        iconSize: 17,
                        style: const ButtonStyle(
                          splashFactory: NoSplash.splashFactory,
                          overlayColor: WidgetStatePropertyAll(
                            Colors.transparent,
                          ),
                        ),
                        icon: Icon(
                          CupertinoIcons.ellipsis,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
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

class _GridCellSkeleton extends StatelessWidget {
  const _GridCellSkeleton();

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: RadioStationGrid._art,
    child: Row(
      children: [
        SkeletonBox(
          width: RadioStationGrid._art,
          height: RadioStationGrid._art,
          borderRadius: 6,
        ),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBox(width: 80, height: 9, borderRadius: 3),
              SizedBox(height: 6),
              SkeletonBox(width: 150, height: 12, borderRadius: 4),
              SizedBox(height: 6),
              SkeletonBox(width: 190, height: 10, borderRadius: 4),
            ],
          ),
        ),
      ],
    ),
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
