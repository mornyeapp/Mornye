import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoColors;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mornye/controllers/clickable_metadata.dart'
    show openLibraryArtist;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/listening_statistics_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics/listening_touch_page.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_choice_chip.dart' show AppChoiceChipGroup;
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/library_view_toggle.dart' show LibraryPill;
import 'package:mornye/widgets/loaded_sliver_fade_in.dart'
    show LoadedSliverFadeIn;
import 'package:mornye/widgets/mornye_chrome.dart' show MornyeSegmentedControl;
import 'package:mornye/widgets/played_songs_actions.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show MediaRowColumns, RadioSectionHeading, mediaRowColumns;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_reveal_group.dart' show SettingsReveal;
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

export 'package:mornye/providers/listening_statistics_provider.dart';

class ListeningStatisticsScreen extends ConsumerStatefulWidget {
  const ListeningStatisticsScreen({super.key});

  @override
  ConsumerState<ListeningStatisticsScreen> createState() =>
      _ListeningStatisticsScreenState();
}

class _ListeningStatisticsScreenState
    extends ConsumerState<ListeningStatisticsScreen> {
  static const _periods = [7, 30, 0];
  static const double _desktopActivityWidth = 640;

  int _days = 7;
  int _year = DateTime.now().year;
  bool _clearing = false;

  /// The last period read, which stays until the next one is.
  ListeningSummary? _shown;

  Future<void> _clear() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.listeningStatsClear,
      message: context.l10n.listeningStatsClearDescription,
      confirmLabel: context.l10n.listeningStatsClear,
      destructive: true,
      filled: false,
    );
    if (!confirmed || !mounted) return;
    setState(() => _clearing = true);
    try {
      await listeningRecorder.clear(ListeningStatisticsStore.instance.clear);
      ref.invalidate(listeningSummaryProvider);
      ref.invalidate(listeningChartProvider);
      ref.invalidate(listeningBarProvider);
      listeningRewindProviders.forEach(ref.invalidate);
    } catch (_) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.listeningStatsClearError),
        );
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (materialRefreshedLayout(context) && !isDesktopPlatform) {
      return ListeningTouchPage(clearing: _clearing, onClear: _clear);
    }
    final period = (days: _days, year: _year);
    var summary = ref.watch(listeningSummaryProvider(period));
    if (summary.value case final read?) {
      _shown = read;
    } else if (_shown case final shown? when summary.isLoading) {
      summary = AsyncData(shown);
    }
    final colors = Theme.of(context).colorScheme;
    if (context.isMornye && isDesktopPlatform) {
      return _buildDesktop(context, period, summary);
    }
    return MornyeSettingsTheme(
      child: Scaffold(
        body: AppRefreshIndicator(
          onRefresh: () => ref.refresh(listeningSummaryProvider(period).future),
          child: CustomScrollView(
            slivers: [
              AppSliverHeader.page(title: context.l10n.listeningStats),
              AppRefreshIndicator.sliver(),
              // Centered at the reading width on tablets, under the title.
              WideListSliverPadding(
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: SettingsGroup(
                        children: [
                          SettingsSwitchItem(
                            icon: Icons.insights_outlined,
                            title: context.l10n.listeningStatsRecord,
                            subtitle: context.l10n.listeningStatsDescription,
                            value: ref
                                .watch(settingsProvider)
                                .listeningStatisticsEnabled,
                            enabled: !_clearing,
                            onChanged: (value) => ref
                                .read(settingsProvider.notifier)
                                .setListeningStatisticsEnabled(value),
                            showDivider: false,
                          ),
                        ],
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: ListeningRewindStrip(
                        margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        heading: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                          child: Semantics(
                            header: true,
                            child: Text(
                              context.l10n.listeningRewind,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _periodSliver(context),
                    LoadedSliverFadeIn(
                      key: const ValueKey('listening-summary-state'),
                      loading: !summary.hasValue && !summary.hasError,
                      sliver: SliverMainAxisGroup(
                        slivers: summary.when(
                          loading: () => [
                            SliverToBoxAdapter(
                              child: _summarySkeleton(context),
                            ),
                          ],
                          error: (error, _) => [
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: ErrorCard(
                                  error: context.l10n.listeningStatsLoadError,
                                  colorScheme: colors,
                                  onRetry: () => ref.invalidate(
                                    listeningSummaryProvider(period),
                                  ),
                                ),
                              ),
                            ),
                          ],
                          data: (data) => _summarySlivers(context, data),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 24, 16, 48),
                        child: ExpressiveButton(
                          text: true,
                          onPressed: _clearing ? null : _clear,
                          icon: Icon(Icons.delete_outline, color: colors.error),
                          child: Text(
                            context.l10n.listeningStatsClear,
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const NavBarSliverSpacer(),
            ],
          ),
        ),
      ),
    );
  }

  /// The period: a connected group across a phone; on a wider Material pane
  /// pills sized to their labels, as the Library's views, with the year's
  /// arrows ending their row.
  Widget _periodSliver(BuildContext context) {
    String label(int days) =>
        days == 0 ? '$_year' : context.l10n.listeningStatsDays(days);
    final arrows = [
      AppIconButton(
        tooltip: context.l10n.listeningStatsPreviousYear,
        onPressed: () => setState(() => _year--),
        icon: const Icon(Icons.chevron_left),
      ),
      AppIconButton(
        tooltip: context.l10n.listeningStatsNextYear,
        onPressed: _year >= DateTime.now().year
            ? null
            : () => setState(() => _year++),
        icon: const Icon(Icons.chevron_right),
      ),
    ];
    if (materialWideLayout(context)) {
      return SliverPadding(
        // Pills carry 4 of their gap on each side.
        padding: const EdgeInsetsDirectional.fromSTEB(12, 16, 16, 16),
        sliver: SliverToBoxAdapter(
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Semantics(
                    container: true,
                    label: context.l10n.listeningStats,
                    child: AppChoiceChipGroup(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final days in _periods)
                            LibraryPill(
                              key: ValueKey('listening-period-$days'),
                              label: label(days),
                              selection: days == _days ? 1 : 0,
                              selected: days == _days,
                              onTap: () {
                                if (days != _days) {
                                  setState(() => _days = days);
                                }
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _yearArrows(context, arrows),
            ],
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.all(16),
      sliver: SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsSegmentedChoice<int>(
              selected: _days,
              onChanged: (days) => setState(() => _days = days),
              semanticLabel: context.l10n.listeningStats,
              options: [
                for (final days in _periods)
                  SettingsSegmentOption(value: days, label: label(days)),
              ],
            ),
            SettingsReveal(
              visible: _days == 0,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: arrows,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Mornye on a computer: the figures sit on the window background under
  /// 15 pt headings, with ranked rows like Up Next's and no cards.
  Widget _buildDesktop(
    BuildContext context,
    ({int days, int year}) period,
    AsyncValue<ListeningSummary> summary,
  ) {
    final edge = wideListInset(context) + desktopPageEdge;
    final loading = !summary.hasValue && !summary.hasError;
    final recording = ref.watch(
      settingsProvider.select((s) => s.listeningStatisticsEnabled),
    );
    return Scaffold(
      body: AppRefreshIndicator(
        onRefresh: () => ref.refresh(listeningSummaryProvider(period).future),
        child: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.listeningStats),
            AppRefreshIndicator.sliver(),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(edge, 4, edge, 48),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverList.list(
                    children: [
                      _desktopPeriodBar(context),
                      const SizedBox(height: 22),
                    ],
                  ),
                  LoadedSliverFadeIn(
                    key: const ValueKey('listening-figures'),
                    loading: loading,
                    sliver: SliverToBoxAdapter(
                      child: _desktopFigures(context, summary),
                    ),
                  ),
                  SliverList.list(
                    children: [
                      ListeningRewindStrip(
                        margin: const EdgeInsets.only(top: 20),
                        heading: RadioSectionHeading(
                          title: context.l10n.listeningRewind,
                          inset: 0,
                        ),
                      ),
                      const SizedBox(height: 20),
                      const DesktopHairline(),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: DesktopCheckRow(
                          title: context.l10n.listeningStatsRecord,
                          note: context.l10n.listeningStatsDescription,
                          value: recording,
                          onChanged: _clearing
                              ? null
                              : (value) => ref
                                    .read(settingsProvider.notifier)
                                    .setListeningStatisticsEnabled(value),
                        ),
                      ),
                      const DesktopHairline(),
                    ],
                  ),
                  LoadedSliverFadeIn(
                    key: const ValueKey('listening-summary-state'),
                    loading: loading,
                    sliver: SliverList.list(
                      children: [
                        ...summary.when(
                          loading: () => [_desktopSkeleton(context)],
                          error: (_, _) => [
                            _desktopNote(
                              context,
                              context.l10n.listeningStatsLoadError,
                              action: DesktopTextAction(
                                label: context.l10n.dialogRetry,
                                onPressed: () => ref.invalidate(
                                  listeningSummaryProvider(period),
                                ),
                              ),
                            ),
                          ],
                          data: (data) =>
                              _desktopSections(context, data, recording),
                        ),
                        if (!loading) ...[
                          const SizedBox(height: 32),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: DesktopTextAction(
                              label: context.l10n.listeningStatsClear,
                              color: CupertinoColors.systemRed.resolveFrom(
                                context,
                              ),
                              onPressed: _clearing ? null : _clear,
                            ),
                          ),
                        ],
                      ],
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

  /// The pointer-sized period switcher, centered as Radio's; the year
  /// arrows sit at the row's end while the year is shown.
  Widget _desktopPeriodBar(BuildContext context) {
    final labels = [
      for (final days in _periods)
        days == 0 ? '$_year' : context.l10n.listeningStatsDays(days),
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
    final width = (labels.length * (widest + 32) + 6).clamp(240.0, 480.0);
    return SizedBox(
      height: 36,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: width,
            child: MornyeSegmentedControl(
              compact: true,
              labels: labels,
              selectedIndex: _periods.indexOf(_days),
              onChanged: (index) => setState(() => _days = _periods[index]),
            ),
          ),
          PositionedDirectional(
            end: 0,
            child: _yearArrows(context, [
              DesktopGlyphButton(
                icon: Icons.chevron_left,
                label: context.l10n.listeningStatsPreviousYear,
                onPressed: () => setState(() => _year--),
              ),
              DesktopGlyphButton(
                icon: Icons.chevron_right,
                label: context.l10n.listeningStatsNextYear,
                onPressed: _year >= DateTime.now().year
                    ? null
                    : () => setState(() => _year++),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  /// The arrows at the end of the periods' row, which fade in and out with
  /// the year.
  Widget _yearArrows(BuildContext context, List<Widget> arrows) =>
      AnimatedSwitcher(
        duration: AppMotion.effects(
          context,
          const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
        ).duration,
        child: _days == 0
            ? Row(
                // Without a key the switcher drops the row at once.
                key: const ValueKey('year-arrows'),
                mainAxisSize: MainAxisSize.min,
                children: arrows,
              )
            : const SizedBox.shrink(),
      );

  /// The total as an album page sets its title (26 pt bold) with the counts
  /// as its 12 pt gray details.
  Widget _desktopFigures(
    BuildContext context,
    AsyncValue<ListeningSummary> summary,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final data = summary.value;
    if (data != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _listenedLabel(context.l10n, data.milliseconds),
            style: theme.textTheme.headlineMedium?.copyWith(
              color: colors.onSurface,
              fontSize: 26,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            context.l10n.listeningStatsTotals(
              data.plays,
              data.tracks.length,
              data.days.length,
            ),
            style: TextStyle(
              fontFamily: theme.textTheme.bodyMedium?.fontFamily,
              fontSize: 12,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      );
    }
    if (!summary.isLoading) return const SizedBox.shrink();
    return const ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(width: 140, height: 28),
          SizedBox(height: 6),
          SkeletonBox(width: 220, height: 12),
        ],
      ),
    );
  }

  /// A short gray line in place of the lists, with an optional action.
  Widget _desktopNote(BuildContext context, String text, {Widget? action}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: theme.textTheme.bodyMedium?.fontFamily,
                fontSize: 13,
                height: 18 / 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (action != null) ...[const SizedBox(height: 8), action],
        ],
      ),
    );
  }

  Widget _desktopSkeleton(BuildContext context) => ExcludeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RadioSectionHeading(
          title: context.l10n.listeningStatsActivity,
          inset: 0,
        ),
        for (var index = 0; index < 7; index++)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 5),
            child: SizedBox(
              width: _desktopActivityWidth,
              child: SkeletonBox(width: double.infinity, height: 12),
            ),
          ),
      ],
    ),
  );

  List<Widget> _desktopSections(
    BuildContext context,
    ListeningSummary data,
    bool recording,
  ) {
    final colors = Theme.of(context).colorScheme;
    final artists = data.artists.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topArtists = artists.take(10).toList();
    final topTracks = data.tracks.take(20).toList();
    final artistArtwork = data.artistArtwork;
    final days = data.days.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final recentDays = days
        .skip((days.length - 7).clamp(0, days.length))
        .toList();
    final peakDay = days.isEmpty
        ? 0
        : days.map((e) => e.value).reduce((a, b) => a > b ? a : b);
    final cacheWidth = (34 * MediaQuery.devicePixelRatioOf(context)).ceil();
    final songs = PlayedSongsList.watch(ref, topTracks);
    final locale = Localizations.localeOf(context).toLanguageTag();

    Widget artistColumn() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RadioSectionHeading(
          title: context.l10n.listeningStatsTopArtists,
          inset: 0,
        ),
        for (final (index, artist) in topArtists.indexed)
          DesktopRankRow(
            rank: index + 1,
            round: true,
            rule: index < topArtists.length - 1,
            title: artist.key,
            subtitle: _listenedLabel(context.l10n, artist.value),
            onTap: () => openLibraryArtist(context, artist.key),
            artwork: artistArtwork[artist.key] == null
                ? ColoredBox(
                    color: colors.onSurface.withValues(alpha: 0.08),
                    child: AppIcon.adaptive(
                      Icons.person_outline,
                      size: 17,
                      color: colors.onSurfaceVariant,
                    ),
                  )
                : PlayerArtwork(
                    artUri: artistArtwork[artist.key],
                    colorScheme: colors,
                    cacheWidth: cacheWidth,
                    iconSize: 17,
                  ),
          ),
      ],
    );

    Widget trackColumn() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            RadioSectionHeading(
              title: context.l10n.listeningStatsTopTracks,
              inset: 0,
            ),
            if (songs.offered)
              PositionedDirectional(
                // The heading's own margins, so both share its line.
                top: context.tokens.gapXl,
                bottom: context.tokens.gapSm,
                end: 0,
                child: DesktopPlayedSongsActions(
                  songs: songs,
                  playlistName: _playlistName(context),
                ),
              ),
          ],
        ),
        for (final (index, total) in topTracks.indexed)
          DesktopRankRow(
            rank: index + 1,
            rule: index < topTracks.length - 1,
            title: total.track.title,
            subtitle: _songDetails(context.l10n, total),
            trailing: _listenedLabel(context.l10n, total.milliseconds),
            onTap: songs.playFrom(total.track),
            artwork: PlayerArtwork(
              artUri: total.track.artwork,
              colorScheme: colors,
              cacheWidth: cacheWidth,
              iconSize: 17,
            ),
          ),
      ],
    );

    return [
      if (data.tracks.isEmpty)
        _desktopNote(
          context,
          recording
              ? context.l10n.listeningStatsEmpty
              : context.l10n.listeningStatsRecordingOff,
        ),
      if (days.isNotEmpty) ...[
        RadioSectionHeading(
          title: context.l10n.listeningStatsActivity,
          inset: 0,
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _desktopActivityWidth),
            child: Column(
              children: [
                for (final day in recentDays)
                  _DesktopActivityRow(
                    label: DateFormat.MMMd(
                      locale,
                    ).format(DateTime.parse(day.key)),
                    minutes: _dayMinutes(day.value),
                    fraction: peakDay == 0 ? 0 : day.value / peakDay,
                  ),
              ],
            ),
          ),
        ),
      ],
      if (topArtists.isNotEmpty || topTracks.isNotEmpty)
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = [
              if (topArtists.isNotEmpty) artistColumn(),
              if (topTracks.isNotEmpty) trackColumn(),
            ];
            // A wide window sets the two lists side by side.
            if (columns.length < 2 || constraints.maxWidth < 960) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: columns,
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: columns[0]),
                const SizedBox(width: 40),
                Expanded(child: columns[1]),
              ],
            );
          },
        ),
    ];
  }

  /// The name a playlist of the shown top songs starts with.
  String _playlistName(BuildContext context) {
    final l10n = context.l10n;
    final period = _days == 0 ? '$_year' : l10n.listeningStatsDays(_days);
    return '${l10n.listeningStatsTopTracks} · $period';
  }

  /// Material rows form an expressive connected list; Mornye keeps plain rows.
  Widget _connectedRow(
    BuildContext context, {
    required int index,
    required int count,
    required Widget child,
  }) {
    if (context.isMornye) return child;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, index == 0 ? 0 : 2, 16, 0),
      child: Material(
        color: settingsGroupColor(context),
        clipBehavior: Clip.antiAlias,
        borderRadius: connectedRowRadius(
          context,
          first: index == 0,
          last: index == count - 1,
        ),
        child: child,
      ),
    );
  }

  /// The totals' card. Material keeps it on the quiet group fill: a figure
  /// is not an action, so it takes no accent container.
  Widget _heroCard(BuildContext context, {required Widget child}) {
    final mornye = context.isMornye;
    if (materialRefreshedLayout(context)) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: settingsGroupColor(context),
            borderRadius: context.tokens.borderRadiusCard,
          ),
          child: Padding(padding: const EdgeInsets.all(24), child: child),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AppContentCard(
        mornyeSurface: false,
        // Material leads with the total as an emphasized hero figure.
        color: mornye ? null : Theme.of(context).colorScheme.primaryContainer,
        child: Padding(padding: EdgeInsets.all(mornye ? 20 : 24), child: child),
      ),
    );
  }

  /// The recent days' bars, in a box of their own on Material.
  Widget _activityBox(BuildContext context, List<Widget> rows) {
    final column = Column(children: rows);
    if (!materialRefreshedLayout(context)) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        // Painted once, as a settings group is.
        child: RepaintBoundary(child: column),
      );
    }
    return SettingsGroup(
      connected: false,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: column,
        ),
      ],
    );
  }

  Widget _summarySkeleton(BuildContext context) {
    return ExcludeSemantics(
      child: Column(
        // Headings start where the loaded page puts them.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heroCard(
            context,
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: 180, height: 44),
                SizedBox(height: 8),
                SkeletonBox(width: double.infinity, height: 20),
              ],
            ),
          ),
          SettingsSectionHeader(title: context.l10n.listeningStatsActivity),
          _activityBox(context, [
            for (var index = 0; index < 7; index++)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SkeletonBox(width: 68, height: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: SkeletonBox(width: double.infinity, height: 12),
                    ),
                    SizedBox(width: 12),
                    SkeletonBox(width: 24, height: 16),
                  ],
                ),
              ),
          ]),
          for (final artists in [true, false]) ...[
            SettingsSectionHeader(
              title: artists
                  ? context.l10n.listeningStatsTopArtists
                  : context.l10n.listeningStatsTopTracks,
            ),
            for (var index = 0; index < 3; index++)
              _connectedRow(
                context,
                index: index,
                count: 3,
                child: ListTile(
                  leading: artists
                      ? const AppShapeClip(
                          kind: AppShapes.artist,
                          child: SkeletonBox(
                            width: 48,
                            height: 48,
                            borderRadius: 0,
                          ),
                        )
                      : const SkeletonBox(width: 48, height: 48),
                  title: const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SkeletonBox(width: 160, height: 16),
                  ),
                  subtitle: const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SkeletonBox(width: 88, height: 12),
                    ),
                  ),
                  trailing: artists
                      ? null
                      : const SkeletonBox(width: 40, height: 12),
                ),
              ),
          ],
        ],
      ),
    );
  }

  List<Widget> _summarySlivers(BuildContext context, ListeningSummary data) {
    final colors = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final artists = data.artists.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topArtists = artists.take(10).toList();
    final topTracks = data.tracks.take(20).toList();
    final artistArtwork = data.artistArtwork;
    final days = data.days.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final recentDays = days
        .skip((days.length - 7).clamp(0, days.length))
        .toList();
    final peakDay = days.isEmpty
        ? 0
        : days.map((e) => e.value).reduce((a, b) => a > b ? a : b);
    final textTheme = Theme.of(context).textTheme;
    final recording = ref.watch(
      settingsProvider.select((s) => s.listeningStatisticsEnabled),
    );
    final refreshed = materialRefreshedLayout(context);
    // Rows' covers follow the boxed rows of the other pages.
    final cover = refreshed ? 52.0 : 48.0;
    final songs = PlayedSongsList.watch(ref, topTracks);
    return [
      SliverToBoxAdapter(
        child: _heroCard(
          context,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _listenedLabel(context.l10n, data.milliseconds),
                style: mornye
                    ? textTheme.headlineMedium
                    : textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        // The box stays quiet; the figure takes the accent.
                        color: refreshed
                            ? colors.primary
                            : colors.onPrimaryContainer,
                      ),
              ),
              const SizedBox(height: 8),
              Text(
                context.l10n.listeningStatsTotals(
                  data.plays,
                  data.tracks.length,
                  data.days.length,
                ),
                style: mornye
                    ? null
                    : textTheme.bodyLarge?.copyWith(
                        color: refreshed
                            ? colors.onSurfaceVariant
                            : colors.onPrimaryContainer,
                      ),
              ),
            ],
          ),
        ),
      ),
      if (data.tracks.isEmpty && refreshed)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: EmptyState(
              inline: true,
              icon: recording ? Icons.insights : Icons.pause_circle_outline,
              title: recording
                  ? context.l10n.listeningStatsEmptyTitle
                  : context.l10n.listeningStatsRecordingOffTitle,
              message: recording
                  ? context.l10n.listeningStatsEmpty
                  : context.l10n.listeningStatsRecordingOff,
            ),
          ),
        )
      else if (data.tracks.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              recording
                  ? context.l10n.listeningStatsEmpty
                  : context.l10n.listeningStatsRecordingOff,
            ),
          ),
        ),
      if (days.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: SettingsSectionHeader(
            title: context.l10n.listeningStatsActivity,
          ),
        ),
        SliverToBoxAdapter(
          child: _activityBox(context, [
            for (final day in recentDays)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 68,
                      child: Text(
                        DateFormat.MMMd(
                          Localizations.localeOf(context).toLanguageTag(),
                        ).format(DateTime.parse(day.key)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: materialExpressiveEnabled(context)
                          ? _ActivityBar(
                              fraction: day.value / peakDay,
                              peak: day.value == peakDay,
                            )
                          : AppProgressIndicator.linear(
                              value: day.value / peakDay,
                              minHeight: 8,
                              wavy: false,
                              borderRadius: BorderRadius.circular(8),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Text(_dayMinutes(day.value)),
                  ],
                ),
              ),
          ]),
        ),
      ],
      ..._rankedLists(
        context,
        artists: [
          for (final (index, artist) in topArtists.indexed)
            _connectedRow(
              context,
              index: index,
              count: topArtists.length,
              child: ListTile(
                leading: ExcludeSemantics(
                  child: AppShapeClip(
                    kind: AppShapes.artist,
                    child: SizedBox.square(
                      dimension: cover,
                      child: artistArtwork[artist.key] == null
                          ? ColoredBox(
                              color: colors.surfaceContainerHighest,
                              child: const AppIcon.adaptive(
                                Icons.person_outline,
                              ),
                            )
                          : PlayerArtwork(
                              artUri: artistArtwork[artist.key],
                              colorScheme: colors,
                              cacheWidth:
                                  (cover *
                                          MediaQuery.devicePixelRatioOf(
                                            context,
                                          ))
                                      .ceil(),
                              iconSize: 24,
                            ),
                    ),
                  ),
                ),
                title: Text(artist.key),
                subtitle: Text(_listenedLabel(context.l10n, artist.value)),
                onTap: () => openLibraryArtist(context, artist.key),
              ),
            ),
        ],
        tracks: [
          for (final (index, total) in topTracks.indexed)
            _connectedRow(
              context,
              index: index,
              count: topTracks.length,
              child: ListTile(
                leading: ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(refreshed ? 10 : 8),
                    child: SizedBox.square(
                      dimension: cover,
                      child: PlayerArtwork(
                        artUri: total.track.artwork,
                        colorScheme: Theme.of(context).colorScheme,
                        cacheWidth:
                            (cover * MediaQuery.devicePixelRatioOf(context))
                                .ceil(),
                        iconSize: 24,
                      ),
                    ),
                  ),
                ),
                title: Text(
                  total.track.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  _songDetails(context.l10n, total),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  _listenedLabel(context.l10n, total.milliseconds),
                ),
                onTap: songs.playFrom(total.track),
              ),
            ),
        ],
        trackActions: songs.offered
            ? Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: PlayedSongsButtons(
                  songs: songs,
                  playlistName: _playlistName(context),
                ),
              )
            : null,
      ),
    ];
  }

  /// The top artists and tracks under their headings: one after the other,
  /// or side by side from an 840 pane on a tablet or computer, as Mornye's
  /// computer sets them.
  List<Widget> _rankedLists(
    BuildContext context, {
    required List<Widget> artists,
    required List<Widget> tracks,
    Widget? trackActions,
  }) {
    final l10n = context.l10n;
    List<Widget> slivers(String title, List<Widget> rows, [Widget? actions]) =>
        [
          if (rows.isNotEmpty)
            SliverToBoxAdapter(child: SettingsSectionHeader(title: title)),
          if (actions != null) SliverToBoxAdapter(child: actions),
          SliverList.list(children: rows),
        ];
    final stacked = [
      ...slivers(l10n.listeningStatsTopArtists, artists),
      ...slivers(l10n.listeningStatsTopTracks, tracks, trackActions),
    ];
    if (!materialWideLayout(context) || artists.isEmpty || tracks.isEmpty) {
      return stacked;
    }
    Widget column(String title, List<Widget> rows, [Widget? actions]) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(title: title),
        ?actions,
        ...rows,
      ],
    );
    return [
      SliverLayoutInfoBuilder<double>(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, width) {
          if (mediaRowColumns(context, width) < 2) {
            return SliverMainAxisGroup(slivers: stacked);
          }
          return SliverToBoxAdapter(
            child: MediaRowColumns.halves(width, [
              column(l10n.listeningStatsTopArtists, artists),
              column(l10n.listeningStatsTopTracks, tracks, trackActions),
            ]),
          );
        },
      ),
    ];
  }
}

/// The artist and how often the song was played.
String _songDetails(AppLocalizations l10n, ListeningTotal total) => [
  total.track.artist.trim().isEmpty ? l10n.unknownArtist : total.track.artist,
  if (total.plays > 0) l10n.listeningRewindPlays(total.plays),
].join(' · ');

/// Listening time in minutes, or in seconds before the first full minute.
String _listenedLabel(AppLocalizations l10n, int milliseconds) =>
    milliseconds >= 1000 && milliseconds < 60000
    ? l10n.spokenSeconds(milliseconds ~/ 1000)
    : l10n.listeningStatsMinutes((milliseconds / 60000).round());

/// A day's figure under the "minutes" heading.
String _dayMinutes(int milliseconds) => milliseconds > 0 && milliseconds < 60000
    ? '<1'
    : '${(milliseconds / 60000).round()}';

/// One day of listening on a computer: the date and minutes in 12 pt gray
/// either side of a thin accent bar on a faint track.
class _DesktopActivityRow extends StatelessWidget {
  const _DesktopActivityRow({
    required this.label,
    required this.minutes,
    required this.fraction,
  });

  final String label;
  final String minutes;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = TextStyle(
      fontFamily: theme.textTheme.bodyMedium?.fontFamily,
      fontSize: 12,
      color: colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return SizedBox(
      height: 22,
      child: Row(
        children: [
          SizedBox(width: 56, child: Text(label, maxLines: 1, style: style)),
          const SizedBox(width: 8),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 6,
                child: ColoredBox(
                  color: colors.onSurface.withValues(alpha: 0.08),
                  child: FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: fraction.clamp(0.0, 1.0),
                    child: ColoredBox(color: colors.primary),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(minutes, textAlign: TextAlign.end, style: style),
          ),
        ],
      ),
    );
  }
}

/// One day of listening activity. The bar grows in on a spatial spring and the
/// busiest day takes the primary color.
class _ActivityBar extends StatelessWidget {
  const _ActivityBar({required this.fraction, required this.peak});

  final double fraction;
  final bool peak;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return Container(
      height: 12,
      decoration: ShapeDecoration(
        color: colors.surfaceContainerHighest,
        shape: const StadiumBorder(),
      ),
      alignment: AlignmentDirectional.centerStart,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0)),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, value, _) => FractionallySizedBox(
          // The spring may overshoot; keep the fill inside its track.
          widthFactor: value.clamp(0.0, 1.0),
          heightFactor: 1,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: peak ? colors.primary : colors.secondary,
              shape: const StadiumBorder(),
            ),
          ),
        ),
      ),
    );
  }
}
