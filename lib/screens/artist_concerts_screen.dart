import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/artist_concert.dart';
import 'package:mornye/screens/concert_detail_screen.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/cover_stand_in.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/desktop/artist_album_sections.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show MediaRowColumns, mediaRowColumns;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

class ArtistConcertsScreen extends StatefulWidget {
  const ArtistConcertsScreen({
    super.key,
    required this.artistName,
    required this.concerts,
    this.coverUrl,
    this.providerId,
  });

  final String artistName;
  final List<ArtistConcert> concerts;
  final String? coverUrl;
  final String? providerId;

  @override
  State<ArtistConcertsScreen> createState() => _ArtistConcertsScreenState();
}

class _ArtistConcertsScreenState extends State<ArtistConcertsScreen> {
  @override
  void dispose() {
    ShellNavigationService.clearChromeBrightness(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) {
      final theme = Theme.of(context);
      final route = ModalRoute.of(context);
      if (route != null) {
        ShellNavigationService.setChromeBrightness(
          owner: this,
          route: route,
          brightness: theme.brightness,
          surface: theme.colorScheme.surface,
        );
      }
    }
    if (context.isMornye && isDesktopPlatform) return _buildDesktop(context);
    return _buildPage(context);
  }

  /// A Mornye computer lists the dates as the artist page sets its albums:
  /// the name over a hairline, then quiet rows with a gray date column.
  Widget _buildDesktop(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final inset = wideListInset(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            automaticallyImplyLeading: false,
            toolbarHeight: 52,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
            flexibleSpace: desktopRowFrost(context),
            leadingWidth: 64,
            leading: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: HeaderCircleButton(
                  icon: CupertinoIcons.back,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  buttonSize: 36,
                  iconSize: 18,
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            sliver: SliverToBoxAdapter(
              child: DesktopArtistHeader(
                name: widget.artistName,
                count: context.l10n.artistUpcomingConcerts,
                buttons: const [],
              ),
            ),
          ),
          if (widget.concerts.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Text(
                  context.l10n.artistNoUpcomingConcerts,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsetsDirectional.only(
                start: inset + DesktopArtistLayout.headerStart,
                end: inset + DesktopArtistLayout.headerLineEnd,
              ),
              sliver: SliverList.builder(
                itemCount: widget.concerts.length,
                itemBuilder: (context, index) => _DesktopConcertRow(
                  concert: widget.concerts[index],
                  last: index == widget.concerts.length - 1,
                  onTap: () => _openConcert(context, widget.concerts[index]),
                ),
              ),
            ),
          const SliverToBoxAdapter(
            child: SizedBox(height: desktopDetailBottomInset),
          ),
        ],
      ),
    );
  }

  Widget _buildPage(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final mornye = context.isMornye;
    final inset = wideListInset(context) + 24;
    // Material's run starts at the page margin, as other boxed lists do.
    final refreshed = materialRefreshedLayout(context);
    final listInset = refreshed ? wideListInset(context) + 16 : inset;
    final noPhoto = refreshed
        ? ColoredBox(
            color: scheme.surfaceContainerHigh,
            child: Center(
              child: AppIcon.adaptive(
                Icons.person,
                size: 56,
                color: scheme.onSurfaceVariant,
              ),
            ),
          )
        : const AppIcon.adaptive(Icons.person, size: 56);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            surfaceTintColor: Colors.transparent,
            // The list passes under the bar, which frosts it.
            backgroundColor: pagesPassUnderBars ? Colors.transparent : null,
            scrolledUnderElevation: pagesPassUnderBars ? 0 : null,
            systemOverlayStyle: context.isMornye
                ? statusIconsOver(Theme.of(context).colorScheme.surface)
                : null,
            flexibleSpace: pagesPassUnderBars
                ? const FrostedBarSpace(child: SizedBox.expand())
                : null,
            leadingWidth: 64,
            leading: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12),
              child: HeaderCircleButton(
                icon: Icons.arrow_back,
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 24, inset, 32),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  AppShapeClip(
                    kind: AppShapes.artist,
                    child: SizedBox.square(
                      dimension: 96,
                      child: widget.coverUrl == null || widget.coverUrl!.isEmpty
                          ? noPhoto
                          : CachedCoverImage(
                              imageUrl: widget.coverUrl!,
                              fit: BoxFit.cover,
                              memCacheWidth: 288,
                              placeholder: (_, url) => CoverStandIn(
                                [url],
                                orElse: ColoredBox(
                                  color: scheme.surfaceContainerHigh,
                                ),
                              ),
                              errorWidget: (_, _, _) => noPhoto,
                            ),
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.artistUpcomingConcerts,
                          style: textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.artistName,
                          style: textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 0, inset, 12),
            sliver: SliverToBoxAdapter(
              child: Text(
                context.l10n.artistAllUpcomingConcerts,
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          if (widget.concerts.isEmpty)
            SliverPadding(
              padding: EdgeInsets.all(inset),
              sliver: SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.event_busy_outlined,
                  title: context.l10n.artistNoUpcomingConcerts,
                ),
              ),
            )
          else if (materialWideLayout(context))
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
              sliver: SliverLayoutInfoBuilder<double>(
                select: (constraints) => constraints.crossAxisExtent,
                builder: (context, width) {
                  final count = widget.concerts.length;
                  // From an 840 pane the dates read down two columns.
                  final columns = mediaRowColumns(context, width);
                  final perColumn = (count + columns - 1) ~/ columns;
                  Widget run(int column) {
                    final start = column * perColumn;
                    final end = math.min(count, start + perColumn);
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        spacing: 2,
                        children: [
                          for (var index = start; index < end; index++)
                            _row(
                              context,
                              widget.concerts[index],
                              first: index == start,
                              last: index == end - 1,
                            ),
                        ],
                      ),
                    );
                  }

                  return SliverToBoxAdapter(
                    child: columns < 2
                        ? run(0)
                        : MediaRowColumns.halves(width, [run(0), run(1)]),
                  );
                },
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: listInset),
              sliver: SliverList.separated(
                itemCount: widget.concerts.length,
                separatorBuilder: (_, _) => mornye
                    ? const Divider(height: 1, indent: 60)
                    : const SizedBox(height: 2),
                itemBuilder: (context, index) => _row(
                  context,
                  widget.concerts[index],
                  first: index == 0,
                  last: index == widget.concerts.length - 1,
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  /// One date: the day on a small tile beside the city and the details.
  Widget _row(
    BuildContext context,
    ArtistConcert concert, {
    required bool first,
    required bool last,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final mornye = context.isMornye;
    final locale = Localizations.localeOf(context).toString();
    final date = DateFormat.MMMEd(locale).format(concert.date);
    final details = [
      if (concert.venue.isNotEmpty) concert.venue,
      DateFormat.y(locale).format(concert.date),
      date,
      if (concert.hasTime) DateFormat.Hm(locale).format(concert.date),
    ].join(' · ');
    final row = InkWell(
      onTap: () => _openConcert(context, concert),
      borderRadius: mornye ? BorderRadius.circular(12) : null,
      child: Padding(
        padding: mornye
            ? const EdgeInsets.symmetric(vertical: 5)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Semantics(
              label: date,
              excludeSemantics: true,
              child: Container(
                width: 48,
                padding: const EdgeInsets.symmetric(vertical: 3),
                decoration: BoxDecoration(
                  color: mornye
                      ? scheme.surfaceContainerHigh
                      : scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(9),
                  border: mornye
                      ? Border.all(color: scheme.outlineVariant)
                      : null,
                ),
                child: Column(
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        DateFormat.MMM(locale).format(concert.date),
                        maxLines: 1,
                        style: TextStyle(
                          color: scheme.primary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        DateFormat.d(locale).format(concert.date),
                        style: textTheme.headlineMedium?.copyWith(height: 1.05),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(concert.location, style: textTheme.bodyLarge),
                  const SizedBox(height: 2),
                  Text(
                    details,
                    maxLines: MediaQuery.textScalerOf(context).scale(1) > 1.3
                        ? null
                        : 1,
                    overflow: MediaQuery.textScalerOf(context).scale(1) > 1.3
                        ? null
                        : TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (mornye) return row;
    return Material(
      color: settingsGroupColor(context),
      clipBehavior: Clip.antiAlias,
      borderRadius: connectedRowRadius(context, first: first, last: last),
      child: row,
    );
  }

  Future<void> _openConcert(BuildContext context, ArtistConcert concert) async {
    await Navigator.of(context).push(
      slidePageRoute<void>(
        page: ConcertDetailScreen(
          artistName: widget.artistName,
          coverUrl: widget.coverUrl,
          providerId: widget.providerId,
          concert: concert,
        ),
      ),
    );
  }
}

/// One date on a Mornye computer: the day in a gray column, the venue in
/// 13 pt over its city, and a hairline under every row but the last.
class _DesktopConcertRow extends StatelessWidget {
  const _DesktopConcertRow({
    required this.concert,
    required this.last,
    required this.onTap,
  });

  static const double height = 50;
  static const double dateWidth = 112;

  final ArtistConcert concert;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toString();
    final date = concert.date;
    final day = DateFormat.MMMEd(locale).format(date);
    final when = [
      DateFormat.y(locale).format(date),
      if (concert.hasTime) DateFormat.Hm(locale).format(date),
    ].join(' · ');
    final venue = concert.venue.isEmpty ? concert.location : concert.venue;
    final city = concert.venue.isEmpty ? '' : concert.location;
    final small = desktopArtistSmallStyle(theme);
    final body = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      height: 16 / 13,
      color: scheme.onSurface,
    );
    return ShelfTileInk(
      onTap: onTap,
      borderRadius: BorderRadius.zero,
      child: Container(
        constraints: const BoxConstraints(minHeight: height),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(bottom: albumCompactSeparatorSide(scheme)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: dateWidth,
              child: Semantics(
                label: '$day $when',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      day,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: body?.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(when, maxLines: 1, style: small),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    venue,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: body,
                  ),
                  if (city.isNotEmpty)
                    Text(
                      city,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
