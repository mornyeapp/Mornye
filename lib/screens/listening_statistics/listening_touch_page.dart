import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart'
    show openLibraryArtist;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/listening_statistics_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics/listening_bars.dart';
import 'package:mornye/screens/listening_statistics/listening_nothing.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/moving_stack.dart';
import 'package:mornye/screens/listening_statistics/riding_cover.dart';
import 'package:mornye/screens/listening_statistics/rolling_time.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart'
    show LoadedSliverFadeIn;
import 'package:mornye/widgets/played_song_menu.dart';
import 'package:mornye/widgets/played_songs_actions.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_reveal_group.dart'
    show SettingsMovingGroup;

/// Listening statistics on a Material phone or tablet: one chart leads the
/// page, and the time, artists and songs follow the day or month chosen in it.
class ListeningTouchPage extends ConsumerStatefulWidget {
  const ListeningTouchPage({
    super.key,
    required this.clearing,
    required this.onClear,
  });

  final bool clearing;
  final VoidCallback onClear;

  @override
  ConsumerState<ListeningTouchPage> createState() => _ListeningTouchPageState();
}

class _ListeningTouchPageState extends ConsumerState<ListeningTouchPage> {
  static const _shortList = 5;
  static const _longList = 20;
  static const double _edge = 24;

  /// The width from which the chart stands beside its figures. A low window
  /// has no height to put it below and turns earlier.
  static const double _sideBySide = 840;

  /// Keeps the chart as it moves between the two layouts.
  final _bars = GlobalKey();

  /// How long the lists wait between two bars while a finger slides.
  static const _listsPace = Duration(milliseconds: 250);

  DateTime _today = DateTime.now();
  late ListeningWindow _window = ListeningWindow.week(_today);

  /// The last window read, which stays until the next one is.
  ListeningChart? _chart;
  final _selected = ValueNotifier<int?>(null);

  /// The bar the lists show: [_selected], a moment behind a sliding finger.
  int? _listed;
  Timer? _listTimer;
  bool _sliding = false;

  /// The songs and artists of [_listed] with their heading's bar.
  ({ListeningSummary summary, int? bar})? _lists;
  List<MapEntry<String, int>>? _ranked;
  bool _all = false;

  final _outlines = ArtistOutlines();

  @override
  void dispose() {
    _listTimer?.cancel();
    _selected.dispose();
    super.dispose();
  }

  void _show(ListeningWindow window) => setState(() {
    _today = DateTime.now();
    _window = window;
    _listTimer?.cancel();
    _listTimer = null;
    _selected.value = _listed = null;
  });

  Future<void> _refresh() {
    setState(() {
      final latest = _selected.value == null && _window.contains(_today);
      _today = DateTime.now();
      // The last days read before midnight end today after it.
      if (latest) {
        _window = switch (_window.span) {
          ListeningSpan.week => ListeningWindow.week(_today),
          ListeningSpan.thirtyDays => ListeningWindow.thirtyDays(_today),
          _ => _window,
        };
      }
    });
    ref.invalidate(listeningBarProvider);
    return ref.refresh(listeningChartProvider(_window).future);
  }

  void _select(int? bar) {
    _selected.value = bar;
    if (!_sliding || bar == null) {
      _listTimer?.cancel();
      _listTimer = null;
      if (_listed != bar) setState(() => _listed = bar);
      return;
    }
    if (_listed == bar) return;
    _listTimer ??= Timer(_listsPace, () {
      _listTimer = null;
      if (mounted && _listed != _selected.value) {
        setState(() => _listed = _selected.value);
      }
    });
  }

  void _slide(bool sliding) {
    _sliding = sliding;
    if (!sliding) _select(_selected.value);
  }

  ListeningWords get _words => ListeningWords.of(context, _today);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final value = ref.watch(listeningChartProvider(_window));
    if (value.value case final read? when read.window == _window) {
      _chart = read;
    }
    final chart = _chart;
    final recording = ref.watch(
      settingsProvider.select((s) => s.listeningStatisticsEnabled),
    );
    // Read with the chart, so the stories are there when it comes.
    ref.listen(listeningRewindPeriodsProvider, (_, _) {});
    final nothing = chart != null && chart.firstDay == null;
    final failed = value.hasError && !value.isLoading;
    final loading = chart == null && !failed;
    return Scaffold(
      body: AppRefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: l10n.listeningStats),
            AppRefreshIndicator.sliver(),
            WideListSliverPadding(
              sliver: LoadedSliverFadeIn(
                key: const ValueKey('listening-chart-state'),
                loading: loading,
                sliver: SliverList.list(
                  children: [
                    if (failed)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: ErrorCard(
                          error: l10n.listeningStatsLoadError,
                          colorScheme: Theme.of(context).colorScheme,
                          onRetry: () =>
                              ref.invalidate(listeningChartProvider(_window)),
                        ),
                      )
                    else if (nothing)
                      ListeningNothing(
                        today: _today,
                        recording: recording,
                        plotHeight: _plotHeight(context),
                        maxWidth: settingsDrawingMaxWidth,
                        edge: _edge,
                        onLook: () =>
                            ref.invalidate(listeningChartProvider(_window)),
                      )
                    else if (chart == null) ...[
                      _periods(context),
                      _loading(context),
                    ] else
                      ..._loaded(context, chart),
                    // The rows below stand far lower under a chart than under
                    // its skeleton, so they wait for it.
                    if (!loading) ...[
                      const SizedBox(height: 24),
                      SettingsMovingGroup(
                        children: [
                          SettingsSwitchItem(
                            icon: Icons.insights_outlined,
                            title: l10n.listeningStatsRecord,
                            subtitle: l10n.listeningStatsDescription,
                            value: recording,
                            enabled: !widget.clearing,
                            onChanged: ref
                                .read(settingsProvider.notifier)
                                .setListeningStatisticsEnabled,
                            showDivider: false,
                          ),
                          if (!nothing)
                            SettingsItem(
                              icon: Icons.delete_outline,
                              iconColor: Theme.of(context).colorScheme.error,
                              title: l10n.listeningStatsClear,
                              titleColor: Theme.of(context).colorScheme.error,
                              showChevron: false,
                              showDivider: false,
                              onTap: widget.clearing ? null : widget.onClear,
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  Widget _periods(BuildContext context) {
    final month = _window.span == ListeningSpan.month;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: SettingsSegmentedChoice<ListeningSpan>(
        selected: month ? ListeningSpan.thirtyDays : _window.span,
        onChanged: (span) => _show(switch (span) {
          ListeningSpan.week => ListeningWindow.week(_today),
          ListeningSpan.year => ListeningWindow.year(
            month ? _window.start.year : _today.year,
          ),
          _ => ListeningWindow.thirtyDays(_today),
        }),
        semanticLabel: context.l10n.listeningStats,
        options: [
          SettingsSegmentOption(
            value: ListeningSpan.week,
            label: context.l10n.listeningStatsDays(7),
          ),
          // A month opened from the year takes the place of the 30 days.
          SettingsSegmentOption(
            value: ListeningSpan.thirtyDays,
            label: month
                ? _words.format('LLLL', _window.start)
                : context.l10n.listeningStatsDays(30),
          ),
          SettingsSegmentOption(
            value: ListeningSpan.year,
            label:
                '${month || _window.byMonth ? _window.start.year : _today.year}',
          ),
        ],
      ),
    );
  }

  Widget _loading(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(_edge, 34, _edge, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkeletonBox(width: 110, height: 18),
          const SizedBox(height: 22),
          const SkeletonBox(width: 210, height: 48),
          const SizedBox(height: 14),
          const SkeletonBox(width: 240, height: 16),
          SizedBox(height: 90 + _plotHeight(context)),
        ],
      ),
    ),
  );

  /// The bars give way on a phone held sideways.
  double _plotHeight(BuildContext context) =>
      (MediaQuery.heightOf(context) * .26).clamp(130, 214);

  List<Widget> _loaded(BuildContext context, ListeningChart chart) {
    final l10n = context.l10n;
    final window = chart.window;
    // A reload may have fewer bars than the one chosen from.
    int? valid(int? bar) => bar != null && bar < window.bars ? bar : null;
    final listed = valid(_selected.value) == null ? null : valid(_listed);
    final previous = _lists?.summary;
    if (listed == null) {
      _lists = (summary: chart.summary, bar: null);
    } else if (ref.watch(listeningBarProvider(window.bar(listed))).value
        case final summary?) {
      _lists = (summary: summary, bar: listed);
    }
    final lists = _lists!;
    // Resolving playback or expanding the list keeps the same artist ranking.
    if (!identical(previous, lists.summary)) _ranked = null;
    final words = _words;
    return [
      // A sliding finger changes the figure and chart immediately. The
      // lists below keep their own pace, including their library lookups.
      ValueListenableBuilder(
        valueListenable: _selected,
        child: _periods(context),
        builder: (context, bar, periods) =>
            _panel(context, chart, valid(bar), words, periods!),
      ),
      if (chart.hasRewind)
        ListeningRewindStrip(
          margin: const EdgeInsets.fromLTRB(16, 28, 16, 0),
          heading: Padding(
            padding: const EdgeInsets.fromLTRB(_edge - 16, 0, _edge - 16, 12),
            child: _heading(context, l10n.listeningRewind),
          ),
        ),
      if (lists.summary.artists.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(_edge, 28, _edge, 12),
          child: _heading(
            context,
            l10n.listeningStatsTopArtists,
            bar: lists.bar == null
                ? null
                : words.bar(window, lists.bar!, short: true),
          ),
        ),
        _artists(context, lists.summary),
      ],
      if (lists.summary.tracks.isNotEmpty)
        ..._songs(
          context,
          words,
          window,
          lists,
          totals: switch (lists.bar) {
            // The line under the time says it already.
            null =>
              words.comparison(chart) == null
                  ? null
                  : words.totals(lists.summary),
            _ when window.byMonth => words.totals(lists.summary),
            // Songs only heard for a few seconds count as no play.
            _ when lists.summary.plays == 0 => null,
            _ => l10n.listeningRewindPlays(lists.summary.plays),
          },
        ),
    ];
  }

  Widget _panel(
    BuildContext context,
    ListeningChart chart,
    int? selected,
    ListeningWords words,
    Widget periods,
  ) {
    final window = chart.window;
    final details = selected != null
        ? words.mostly(chart.mostPlayed[selected])
        : words.details(chart);
    final detailsStyle = Theme.of(context).textTheme.bodyLarge?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final figures = [
      _header(context, chart, selected, words),
      Padding(
        padding: const EdgeInsets.fromLTRB(_edge, 0, _edge, 0),
        child: RollingTime(
          milliseconds: selected == null
              ? chart.summary.milliseconds
              : chart.bars[selected],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(_edge, 6, _edge, 0),
        child: Stack(
          children: [
            // Two lines are kept free, or the chart would jump under a finger
            // that slides from a short title to a long one.
            ExcludeSemantics(child: Text('\n', style: detailsStyle)),
            Text(
              details,
              maxLines: selected == null ? 3 : 2,
              overflow: TextOverflow.ellipsis,
              style: detailsStyle,
            ),
          ],
        ),
      ),
    ];
    final bars = ListeningBars(
      key: _bars,
      chart: chart,
      today: _today,
      selected: selected,
      onSelected: _select,
      onSliding: _slide,
      timeLabel: words.time,
      barLabel: (bar) => words.bar(window, bar),
      coverShape: (bar) => _outlines.of(words.artist(chart.mostPlayed[bar]!)),
      plotHeight: _plotHeight(context),
    );
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth <
              (MediaQuery.heightOf(context) < 480 ? 600 : _sideBySide)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [periods, ...figures, bars],
            )
          : Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [periods, ...figures],
                  ),
                ),
                Expanded(flex: 3, child: bars),
              ],
            ),
    );
  }

  /// What the figures are of, and the way to the windows beside it.
  Widget _header(
    BuildContext context,
    ListeningChart chart,
    int? selected,
    ListeningWords words,
  ) {
    final l10n = context.l10n;
    final window = chart.window;
    final first = chart.firstDay!;
    final label = selected == null
        ? words.window(window)
        : words.bar(window, selected);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(_edge, 10, 16, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (selected != null) ...[
              if (window.byMonth && chart.bars[selected] > 0)
                AppActionButton(
                  tonal: true,
                  onPressed: () => _show(
                    ListeningWindow.month(window.start.year, selected + 1),
                  ),
                  icon: const Icon(Icons.zoom_in),
                  label: Text(l10n.listeningStatsSeeMonth(label)),
                ),
              AppIconButton(
                tooltip: l10n.listeningStatsWholePeriod,
                onPressed: () => _select(null),
                icon: const Icon(Icons.close),
              ),
            ] else ...[
              AppIconButton(
                tooltip: l10n.listeningStatsEarlier,
                onPressed: first.isBefore(window.start)
                    ? () => _show(window.step(-1))
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              AppIconButton(
                tooltip: l10n.listeningStatsLater,
                onPressed: window.end.isAfter(_today)
                    ? null
                    : () => _show(window.later(DateTime.now())),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// A list's heading, with the day or month it is of when one is chosen.
  Widget _heading(BuildContext context, String title, {String? bar}) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Text.rich(
        TextSpan(
          text: title,
          children: [
            if (bar != null)
              TextSpan(
                text: ' · $bar',
                style: TextStyle(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  /// The artists as a row of covers that get smaller down the ranks.
  Widget _artists(BuildContext context, ListeningSummary summary) {
    const sizes = [112.0, 94.0, 82.0, 74.0, 68.0, 64.0, 62.0, 60.0];
    const tallest = 112.0;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final artwork = summary.artistArtwork;
    final artists = _ranked ??=
        (summary.artists.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value)))
            .take(10)
            .toList();
    final scaler = MediaQuery.textScalerOf(context);
    final name = theme.textTheme.titleSmall!.copyWith(
      fontWeight: FontWeight.w600,
    );
    final time = theme.textTheme.bodySmall!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    double line(TextStyle style) =>
        scaler.scale(style.fontSize!) * (style.height ?? 1.4);
    final height = tallest + 8 + line(name) + line(time) + 8;
    final cacheWidth = (tallest * MediaQuery.devicePixelRatioOf(context))
        .ceil();
    final grow = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    var start = 0.0;
    final items = <MovingItem>[];
    for (final (index, MapEntry(key: artist, value: milliseconds))
        in artists.indexed) {
      final size = sizes[math.min(index, sizes.length - 1)];
      final slot = math.max(size, 88.0);
      items.add(
        MovingItem(
          id: artist,
          start: start,
          top: 0,
          width: slot,
          height: height,
          child: Semantics(
            button: true,
            child: ExpressivePressable(
              onTap: () => openLibraryArtist(context, artist),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(20)),
              ),
              child: Column(
                children: [
                  SizedBox(
                    height: tallest,
                    child: Center(
                      child: AnimatedContainer(
                        duration: grow.duration,
                        curve: grow.curve,
                        width: size,
                        height: size,
                        child: ClipPath(
                          clipper: SoftShapeClipper(_outlines.of(artist)),
                          child: artwork[artist] == null
                              ? ColoredBox(
                                  color:
                                      theme.colorScheme.surfaceContainerHighest,
                                  child: AppIcon.adaptive(
                                    Icons.person_outline,
                                    size: size * .38,
                                  ),
                                )
                              : PlayerArtwork(
                                  artUri: artwork[artist],
                                  colorScheme: theme.colorScheme,
                                  cacheWidth: cacheWidth,
                                  iconSize: 28,
                                ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: name,
                  ),
                  Text(
                    listeningTime(l10n, milliseconds),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: time,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      start += slot + 12;
    }
    return SizedBox(
      height: height,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: MovingStack(items: items, width: start - 12, height: height),
      ),
    );
  }

  List<Widget> _songs(
    BuildContext context,
    ListeningWords words,
    ListeningWindow window,
    ({ListeningSummary summary, int? bar}) lists, {
    required String? totals,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tracks = lists.summary.tracks;
    final longList = tracks.length <= _longList
        ? tracks
        : tracks.take(_longList).toList();
    final shown = _all || longList.length <= _shortList
        ? longList
        : longList.take(_shortList).toList();
    // The buttons and a tap play the whole list, shown or not.
    final songs = PlayedSongsList.watch(ref, longList);
    final scaler = MediaQuery.textScalerOf(context);
    final large = scaler.scale(16) > 20;
    final title = theme.textTheme.titleMedium!;
    final small = theme.textTheme.bodyMedium!.copyWith(
      color: colors.onSurfaceVariant,
    );
    double line(TextStyle style) =>
        scaler.scale(style.fontSize!) * (style.height ?? 1.4);
    final row = math.max(
      72.0,
      line(title) + line(small) * (large ? 2 : 1) + 24,
    );
    final cacheWidth = (52 * MediaQuery.devicePixelRatioOf(context)).ceil();
    final period = lists.bar == null
        ? words.window(window)
        : words.bar(window, lists.bar!, short: true);
    final days = lists.bar == null ? null : window.bar(lists.bar!);
    final stretch = (
      start: days?.start ?? window.start,
      end: days?.end ?? window.end,
      name: period,
    );
    // Offered but not ready lasts for the few frames of a lookup. The buttons
    // keep their colours through it, or they would blink with every bar.
    void waiting() {}
    return [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(_edge, 28, 16, 0),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            _heading(context, l10n.listeningStatsTopTracks),
            if (songs.offered)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppActionButton(
                    onPressed: songs.ready ? songs.playAll : waiting,
                    icon: const Icon(Icons.play_arrow),
                    label: Text(l10n.tooltipPlay),
                  ),
                  AppIconButton.filledTonal(
                    tooltip: l10n.homeMixSaveAsPlaylist,
                    onPressed: songs.ready
                        ? () => songs.save(
                            context,
                            '${l10n.listeningStatsTopTracks} · $period',
                          )
                        : waiting,
                    icon: const Icon(Icons.playlist_add),
                  ),
                ],
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(_edge, 4, _edge, 12),
        child: totals == null
            ? null
            : Text(
                totals,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: MovingStack(
          height: shown.length * (row + 2) - 2,
          items: [
            for (final (index, total) in shown.indexed)
              MovingItem(
                id: total.track.key,
                start: 0,
                top: index * (row + 2),
                height: row,
                child: Builder(
                  builder: (row) => DesktopContextMenuRegion(
                    touch: true,
                    onContextMenu: (position) => showPlayedSongMenu(
                      row,
                      ref,
                      position,
                      songs: songs,
                      track: total.track,
                      stretch: stretch,
                    ),
                    child: _SongRow(
                      total: total,
                      artist: words.artist(total.track),
                      time: listeningTime(l10n, total.milliseconds),
                      timeBelow: large,
                      first: index == 0,
                      last: index == shown.length - 1,
                      cacheWidth: cacheWidth,
                      onTap: songs.playFrom(total.track),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      if (longList.length > _shortList)
        Center(
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(
                _all ? l10n.listeningStatsShowLess : l10n.searchShowAll,
              ),
            ),
          ),
        ),
    ];
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.total,
    required this.artist,
    required this.time,
    required this.timeBelow,
    required this.first,
    required this.last,
    required this.cacheWidth,
    required this.onTap,
  });

  final ListeningTotal total;
  final String artist;
  final String time;

  /// Large text leaves no room for the time at the row's end.
  final bool timeBelow;
  final bool first;
  final bool last;
  final int cacheWidth;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final plays = total.plays > 0
        ? ' · ${context.l10n.listeningRewindPlays(total.plays)}'
        : '';
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: Material(
          color: settingsGroupColor(context),
          clipBehavior: Clip.antiAlias,
          borderRadius: connectedRowRadius(context, first: first, last: last),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(10, 0, 16, 0),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox.square(
                        dimension: 52,
                        child: PlayerArtwork(
                          artUri: total.track.artwork,
                          colorScheme: colors,
                          cacheWidth: cacheWidth,
                          iconSize: 24,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          total.track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          '$artist$plays',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                        if (timeBelow) Text(time, maxLines: 1, style: small),
                      ],
                    ),
                  ),
                  if (!timeBelow) ...[
                    const SizedBox(width: 12),
                    Text(
                      time,
                      style: small?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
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
