import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:mornye/controllers/clickable_metadata.dart'
    show openLibraryArtist;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/listening_statistics_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics/desk/listening_desk_page.dart';
import 'package:mornye/screens/listening_statistics/listening_touch_page.dart';
import 'package:mornye/screens/listening_statistics/mornye/mornye_listening_page.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/app_alert_dialog.dart';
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
import 'package:mornye/widgets/loaded_sliver_fade_in.dart'
    show LoadedSliverFadeIn;
import 'package:mornye/widgets/played_songs_actions.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_reveal_group.dart' show SettingsReveal;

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
    if (isDesktopPlatform && !context.isMornye) {
      return ListeningDeskPage(clearing: _clearing, onClear: _clear);
    }
    if (materialRefreshedLayout(context)) {
      return ListeningTouchPage(clearing: _clearing, onClear: _clear);
    }
    // A television keeps plain rows, which its remote goes through.
    if (!isAndroidTv) {
      return MornyeListeningPage(clearing: _clearing, onClear: _clear);
    }
    final period = (days: _days, year: _year);
    var summary = ref.watch(listeningSummaryProvider(period));
    if (summary.value case final read?) {
      _shown = read;
    } else if (_shown case final shown? when summary.isLoading) {
      summary = AsyncData(shown);
    }
    final colors = Theme.of(context).colorScheme;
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

  /// The period: a connected group with the year's arrows under it.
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

  /// The totals' card.
  Widget _heroCard(BuildContext context, {required Widget child}) {
    final mornye = context.isMornye;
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

  /// The recent days' bars.
  Widget _activityBox(List<Widget> rows) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    // Painted once, as a settings group is.
    child: RepaintBoundary(child: Column(children: rows)),
  );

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
          _activityBox([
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
    const cover = 48.0;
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
                        color: colors.onPrimaryContainer,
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
                        color: colors.onPrimaryContainer,
                      ),
              ),
            ],
          ),
        ),
      ),
      if (data.tracks.isEmpty)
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
          child: _activityBox([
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
                    borderRadius: BorderRadius.circular(8),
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

  /// The top artists and tracks under their headings, one after the other.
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
    return [
      ...slivers(l10n.listeningStatsTopArtists, artists),
      ...slivers(l10n.listeningStatsTopTracks, tracks, trackActions),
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
