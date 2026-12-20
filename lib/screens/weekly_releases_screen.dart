import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart'
    show ShimmerLoading, SkeletonBox;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/desktop_album_grid.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopTextAction;
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/mornye_chrome.dart' show MornyeSegmentedControl;
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show RadioSectionHeading;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart'
    show
        TrackCard,
        TrackCardSegment,
        TrackCardStyle,
        materialRowCoverRadius,
        materialRowCoverSize;

class WeeklyReleasesScreen extends ConsumerStatefulWidget {
  const WeeklyReleasesScreen({super.key, this.days = 7});

  final int days;

  @override
  ConsumerState<WeeklyReleasesScreen> createState() =>
      _WeeklyReleasesScreenState();
}

class _WeeklyReleasesScreenState extends ConsumerState<WeeklyReleasesScreen> {
  late int _days = widget.days;
  bool _refresh = false;

  Future<void> _reload() async {
    if (_refresh) return;
    setState(() => _refresh = true);
    try {
      await ref.refresh(weeklyReleasesProvider(true).future).then((_) {});
      if (mounted) ref.invalidate(weeklyReleasesProvider(false));
    } catch (_) {
      // The provider displays the failure without leaving refresh latched on.
    } finally {
      if (mounted) setState(() => _refresh = false);
    }
  }

  /// No period can help then, so the empty page says how to add artists.
  bool _noFavoriteArtists() => ref.watch(
    libraryCollectionsProvider.select(
      (s) => s.isLoaded && s.favoriteArtists.isEmpty,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(weeklyReleasesProvider(_refresh));
    if (context.isMornye && isDesktopPlatform) {
      return _buildDesktop(context, feed);
    }
    return Scaffold(
      body: AppRefreshIndicator(
        onRefresh: _reload,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            AppSliverHeader.page(title: context.l10n.weeklyReleases),
            AppRefreshIndicator.sliver(),
            // Centered at the reading width on tablets, under the title.
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // A phone sets the note quietly under the
                          // title's 24.
                          if (materialPhoneLayout(context))
                            Padding(
                              padding: const EdgeInsetsDirectional.only(
                                start: 8,
                                end: 8,
                              ),
                              child: Text(
                                context.l10n.weeklyReleasesDescription,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            )
                          else
                            Text(context.l10n.weeklyReleasesDescription),
                          const SizedBox(height: 16),
                          SettingsSegmentedChoice<int>(
                            selected: _days,
                            onChanged: (days) => setState(() => _days = days),
                            semanticLabel: context.l10n.weeklyReleases,
                            options: [
                              for (final days in [7, 30])
                                SettingsSegmentOption(
                                  value: days,
                                  label: context.l10n.listeningStatsDays(days),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  ...fadeLoadedState(
                    context,
                    loading: !feed.hasValue && !feed.hasError,
                    key: const ValueKey('weekly-releases-state'),
                    feed.when(
                      loading: () => [
                        const SliverToBoxAdapter(
                          child: Center(child: AppLoadingIndicator()),
                        ),
                      ],
                      error: (_, _) => [
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: ErrorCard(
                              // Nothing can be pulled with a mouse; Retry stays.
                              // A phone's Retry says it already.
                              error:
                                  isDesktopPlatform ||
                                      materialPhoneLayout(context)
                                  ? context.l10n.weeklyReleasesLoadErrorNoPull
                                  : context.l10n.weeklyReleasesLoadError,
                              colorScheme: Theme.of(context).colorScheme,
                              onRetry: _reload,
                            ),
                          ),
                        ),
                      ],
                      data: (data) {
                        final releases = data.inPeriod(DateTime.now(), _days);
                        return [
                          if (data.unavailableArtists.isNotEmpty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text(
                                  '${context.l10n.weeklyReleasesUnavailable}\n'
                                  '${data.unavailableArtists.join(', ')}',
                                ),
                              ),
                            ),
                          if (releases.isEmpty && _noFavoriteArtists())
                            SliverToBoxAdapter(
                              child: EmptyState(
                                icon: Icons.favorite_border,
                                title: context
                                    .l10n
                                    .collectionFavoriteArtistsEmptyTitle,
                                message: context
                                    .l10n
                                    .weeklyReleasesNoFavoritesMessage,
                              ),
                            )
                          else if (releases.isEmpty)
                            SliverToBoxAdapter(
                              child: EmptyState(
                                icon: Icons.new_releases_outlined,
                                title: context.l10n.weeklyReleasesEmpty,
                              ),
                            ),
                          if (releases.isNotEmpty)
                            SliverList.separated(
                              itemCount: releases.length,
                              separatorBuilder: (_, _) => context.isMornye
                                  ? const Divider(height: 1, indent: 88)
                                  : materialPhoneLayout(context)
                                  ? const SizedBox.shrink()
                                  : const SizedBox(height: 2),
                              itemBuilder: (context, index) {
                                final release = releases[index];
                                if (materialPhoneLayout(context)) {
                                  return _PhoneReleaseRow(
                                    release: release,
                                    index: index,
                                    count: releases.length,
                                  );
                                }
                                final tile = ListTile(
                                  leading: release.coverUrl == null
                                      ? const SizedBox(
                                          width: 56,
                                          height: 56,
                                          child: AppIcon.adaptive(
                                            Icons.album_outlined,
                                          ),
                                        )
                                      : CachedCoverImage(
                                          imageUrl: release.coverUrl!,
                                          width: 56,
                                          height: 56,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                  title: Text(release.name),
                                  subtitle: Text(
                                    '${release.artist}\n${DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag()).format(release.date)}',
                                  ),
                                  onTap: () => navigateToAlbum(
                                    context,
                                    albumName: release.name,
                                    albumId: release.id,
                                    artistName: release.artist,
                                    coverUrl: release.coverUrl,
                                    extensionId: release.providerId,
                                  ),
                                );
                                if (context.isMornye) return tile;
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: Material(
                                    color: settingsGroupColor(context),
                                    clipBehavior: Clip.antiAlias,
                                    borderRadius: connectedRowRadius(
                                      context,
                                      first: index == 0,
                                      last: index == releases.length - 1,
                                    ),
                                    child: tile,
                                  ),
                                );
                              },
                            ),
                        ];
                      },
                    ),
                  ),
                ],
              ),
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// Mornye on a computer: the releases as the Library's album grid, a
  /// 15 pt heading over each week, on the window background.
  Widget _buildDesktop(
    BuildContext context,
    AsyncValue<WeeklyReleaseFeed> feed,
  ) {
    final edge = wideListInset(context) + DesktopAlbumGrid.edge;
    final l10n = context.l10n;
    final gray = TextStyle(
      fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
      fontSize: 12,
      height: 16 / 12,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final data = feed.value;
    return Scaffold(
      body: AppRefreshIndicator(
        onRefresh: _reload,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            AppSliverHeader.page(title: l10n.weeklyReleases),
            AppRefreshIndicator.sliver(),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(edge, 4, edge, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _desktopPeriodBar(context),
                    const SizedBox(height: 18),
                    Text(l10n.weeklyReleasesDescription, style: gray),
                    if (data != null && data.unavailableArtists.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${l10n.weeklyReleasesUnavailable}\n'
                        '${data.unavailableArtists.join(', ')}',
                        style: gray,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(edge, 0, edge, 48),
              sliver: feed.when(
                loading: () => _desktopSkeleton(context),
                error: (_, _) => _desktopNote(
                  context,
                  l10n.weeklyReleasesLoadErrorNoPull,
                  action: DesktopTextAction(
                    label: l10n.dialogRetry,
                    onPressed: _reload,
                  ),
                ),
                data: (data) {
                  final releases = data.inPeriod(DateTime.now(), _days);
                  if (releases.isEmpty) {
                    return _noFavoriteArtists()
                        ? _desktopNote(
                            context,
                            l10n.collectionFavoriteArtistsEmptyTitle,
                            message: l10n.weeklyReleasesNoFavoritesMessage,
                          )
                        : _desktopNote(context, l10n.weeklyReleasesEmpty);
                  }
                  return SliverMainAxisGroup(
                    slivers: [
                      for (final week in _releaseWeeks(
                        releases,
                        MaterialLocalizations.of(context).firstDayOfWeekIndex,
                      )) ...[
                        SliverToBoxAdapter(
                          child: RadioSectionHeading(
                            title: _weekName(context, week.start),
                            inset: 0,
                          ),
                        ),
                        SliverDesktopAlbumGrid(
                          itemCount: week.releases.length,
                          itemBuilder: (context, index) =>
                              _desktopTile(context, week.releases[index]),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// The pointer-sized period switcher, centered as Radio's.
  Widget _desktopPeriodBar(BuildContext context) {
    final labels = [
      for (final days in _periods) context.l10n.listeningStatsDays(days),
    ];
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600);
    var widest = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return Center(
      child: SizedBox(
        width: (labels.length * (widest + 32) + 6).clamp(240.0, 480.0),
        child: Semantics(
          label: context.l10n.weeklyReleases,
          child: MornyeSegmentedControl(
            compact: true,
            labels: labels,
            selectedIndex: math.max(0, _periods.indexOf(_days)),
            onChanged: (index) => setState(() => _days = _periods[index]),
          ),
        ),
      ),
    );
  }

  /// A week's name: the dates it spans, ending today for the current one.
  String _weekName(BuildContext context, DateTime start) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final last = DateTime(start.year, start.month, start.day + 6);
    final end = last.isAfter(today) ? today : last;
    final locale = Localizations.localeOf(context).toLanguageTag();
    String date(DateTime day) => day.year == now.year
        ? DateFormat.MMMd(locale).format(day)
        : DateFormat.yMMMd(locale).format(day);
    if (!end.isAfter(start)) return date(start);
    return '${date(start)} – ${date(end)}';
  }

  Widget _desktopTile(BuildContext context, WeeklyRelease release) {
    final cacheWidth =
        ((220 * MediaQuery.devicePixelRatioOf(context)).round() + 63) ~/
        64 *
        64;
    return DesktopAlbumTile(
      cover: PlayerArtwork(
        artUri: release.coverUrl,
        colorScheme: Theme.of(context).colorScheme,
        cacheWidth: cacheWidth,
        iconSize: 40,
      ),
      title: release.name,
      subtitle: release.artist,
      onTap: () => navigateToAlbum(
        context,
        albumName: release.name,
        albumId: release.id,
        artistName: release.artist,
        coverUrl: release.coverUrl,
        extensionId: release.providerId,
      ),
    );
  }

  /// A short centered gray line in place of the grid, with an optional
  /// second line and action.
  Widget _desktopNote(
    BuildContext context,
    String text, {
    String? message,
    Widget? action,
  }) {
    final theme = Theme.of(context);
    final style = TextStyle(
      fontFamily: theme.textTheme.bodyMedium?.fontFamily,
      fontSize: 13,
      height: 18 / 13,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 64),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              children: [
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: message == null
                      ? style
                      : style.copyWith(
                          color: theme.colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                ),
                if (message != null) ...[
                  const SizedBox(height: 4),
                  Text(message, textAlign: TextAlign.center, style: style),
                ],
                if (action != null) ...[const SizedBox(height: 8), action],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A heading and a row of covers in the grid's shape while the first
  /// check runs.
  Widget _desktopSkeleton(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(top: 24, bottom: 16),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: ExcludeSemantics(
              child: ShimmerLoading(child: SkeletonBox(width: 120, height: 14)),
            ),
          ),
        ),
      ),
      SliverDesktopAlbumGrid(
        itemCount: DesktopAlbumGrid.columns(
          MediaQuery.widthOf(context) - 2 * DesktopAlbumGrid.edge,
        ),
        itemBuilder: (context, _) => ExcludeSemantics(
          child: ShimmerLoading(
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(
                    width: constraints.maxWidth,
                    height: constraints.maxWidth,
                    borderRadius: DesktopAlbumGrid.radius,
                  ),
                  const SizedBox(height: 9),
                  SkeletonBox(
                    width: constraints.maxWidth * 0.7,
                    height: 10,
                    borderRadius: 3,
                  ),
                  const SizedBox(height: 7),
                  SkeletonBox(
                    width: constraints.maxWidth * 0.45,
                    height: 10,
                    borderRadius: 3,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

const _periods = [7, 30];

/// A release on a Material phone: a row of the boxed run with the 52dp
/// cover, the artist and the date on one line.
class _PhoneReleaseRow extends StatelessWidget {
  const _PhoneReleaseRow({
    required this.release,
    required this.index,
    required this.count,
  });

  final WeeklyRelease release;
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(materialRowCoverRadius);
    final cover = release.coverUrl;
    final date = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(release.date);
    return TrackCardSegment.at(
      index: index,
      count: count,
      child: TrackCard(
        style: TrackCardStyle.filled,
        leading: cover == null
            ? ClipRRect(
                borderRadius: radius,
                child: SizedBox.square(
                  dimension: materialRowCoverSize,
                  child: ColoredBox(
                    color: colors.surfaceContainerHighest,
                    child: Center(
                      child: AppIcon.adaptive(
                        Icons.album_outlined,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              )
            : CachedCoverImage(
                imageUrl: cover,
                width: materialRowCoverSize,
                height: materialRowCoverSize,
                borderRadius: radius,
              ),
        leadingWidth: materialRowCoverSize,
        leadingRadius: radius,
        title: release.name,
        subtitle: Text(
          '${release.artist} · $date',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: () => navigateToAlbum(
          context,
          albumName: release.name,
          albumId: release.id,
          artistName: release.artist,
          coverUrl: release.coverUrl,
          extensionId: release.providerId,
        ),
      ),
    );
  }
}

/// [releases] by the week they came out in, newest week first; a week
/// starts on the locale's [firstDay] (0 is Sunday).
List<({DateTime start, List<WeeklyRelease> releases})> _releaseWeeks(
  List<WeeklyRelease> releases,
  int firstDay,
) {
  final weeks = <DateTime, List<WeeklyRelease>>{};
  final sorted = [...releases]..sort((a, b) => b.date.compareTo(a.date));
  for (final release in sorted) {
    final day = release.date;
    final offset = (day.weekday % 7 - firstDay) % 7;
    final start = DateTime(day.year, day.month, day.day - offset);
    weeks.putIfAbsent(start, () => []).add(release);
  }
  return [
    for (final MapEntry(:key, :value) in weeks.entries)
      (start: key, releases: value),
  ];
}
