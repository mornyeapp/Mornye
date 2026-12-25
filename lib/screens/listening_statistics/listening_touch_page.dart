import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart'
    show openLibraryArtist;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/listening_statistics_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics/listening_bars.dart';
import 'package:mornye/screens/listening_statistics/moving_stack.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/played_songs_actions.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Listening time as "7 h 50 min", or in seconds before the first minute.
String listeningTime(AppLocalizations l10n, int milliseconds) {
  if (milliseconds >= 1000 && milliseconds < 60000) {
    return l10n.spokenSeconds(milliseconds ~/ 1000);
  }
  final minutes = (milliseconds / 60000).round();
  return minutes < 60
      ? l10n.listeningStatsMinutes(minutes)
      : l10n.listeningStatsHoursMinutes(minutes ~/ 60, minutes % 60);
}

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
  int? _selected;

  /// The bar the lists show: [_selected], a moment behind a sliding finger.
  int? _listed;
  Timer? _listTimer;
  bool _sliding = false;

  /// The songs and artists of [_listed] with their heading's bar.
  ({ListeningSummary summary, int? bar})? _lists;
  bool _all = false;

  /// Looks for the first song after Shuffle library on the empty page.
  Timer? _firstSong;
  final _shapes = <String, SoftShape>{};

  @override
  void dispose() {
    _listTimer?.cancel();
    _firstSong?.cancel();
    super.dispose();
  }

  void _show(ListeningWindow window) => setState(() {
    _today = DateTime.now();
    _window = window;
    _listTimer?.cancel();
    _selected = _listed = null;
  });

  Future<void> _refresh() {
    setState(() {
      final latest = _selected == null && _window.contains(_today);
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
    setState(() => _selected = bar);
    if (!_sliding) {
      _listTimer?.cancel();
      _listTimer = null;
      setState(() => _listed = bar);
      return;
    }
    _listTimer ??= Timer(_listsPace, () {
      _listTimer = null;
      if (mounted) setState(() => _listed = _selected);
    });
  }

  void _slide(bool sliding) {
    _sliding = sliding;
    if (!sliding) _select(_selected);
  }

  /// Every artist keeps an outline of its own while the page is open.
  SoftShape _shapeOf(String artist) => _shapes[artist] ??= () {
    const shapes = [
      SoftShape.cookie9,
      SoftShape.sun,
      SoftShape.flower,
      SoftShape.cookie6,
      SoftShape.burst,
      SoftShape.puff,
      SoftShape.cookie4,
      SoftShape.clover,
      SoftShape.hexagon,
      SoftShape.cookie7,
      SoftShape.circle,
      SoftShape.cookie12,
    ];
    return shapes[_shapes.length % shapes.length];
  }();

  Future<void> _shuffle() async {
    final started = await ref
        .read(musicPlayerControllerProvider)
        .shuffleLibrary();
    if (!mounted) return;
    if (!started) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.nowPlayingLibraryEmpty),
      );
      return;
    }
    _firstSong?.cancel();
    _firstSong = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (timer.tick > 15 || _chart?.firstDay != null) return timer.cancel();
      ref.invalidate(listeningChartProvider(_window));
    });
  }

  String _name(ListeningTrack track) =>
      track.artist.trim().isEmpty ? context.l10n.unknownArtist : track.artist;

  String _format(String skeleton, DateTime date) => DateFormat(
    skeleton,
    Localizations.localeOf(context).toLanguageTag(),
  ).format(date);

  /// A bar in words: "Thursday, 24 December", "Today" or "July".
  String _barName(ListeningWindow window, int bar, {bool short = false}) {
    final date = window.bar(bar).start;
    if (window.byMonth) return _format('LLLL', date);
    if (calendarDay(date) == calendarDay(_today)) return context.l10n.dateToday;
    final year = date.year == _today.year ? '' : 'y';
    return _format('${year}MMMM${short ? '' : 'EEEE'}d', date);
  }

  String _windowName(ListeningWindow window) {
    final l10n = context.l10n;
    switch (window.span) {
      case ListeningSpan.month:
        return _format('yMMMM', window.start);
      case ListeningSpan.year:
        return window.start.year == _today.year
            ? l10n.listeningStatsThisYear
            : '${window.start.year}';
      case ListeningSpan.week || ListeningSpan.thirtyDays:
        if (window.contains(DateTime(_today.year, _today.month, _today.day))) {
          return l10n.listeningStatsLastDays(window.days);
        }
        final last = window.bar(window.bars - 1).start;
        final form = last.year == _today.year ? 'MMMd' : 'yMMMd';
        return '${_format(form, window.start)} – ${_format(form, last)}';
    }
  }

  /// How the window compares with the one before, or null without one.
  String? _comparison(ListeningChart chart) {
    final before = chart.beforeMilliseconds;
    if (before == null || before == 0) return null;
    final l10n = context.l10n;
    final window = chart.window;
    final change = chart.summary.milliseconds - before;
    if (change.abs() < math.max(60000, before * .02)) {
      return l10n.listeningStatsSame;
    }
    final more = change > 0;
    final time = listeningTime(l10n, change.abs());
    final goesOn = window.goesOn(_today);
    return switch (window.span) {
      ListeningSpan.month when goesOn =>
        more
            ? l10n.listeningStatsMoreMonthSoFar(time)
            : l10n.listeningStatsLessMonthSoFar(time),
      ListeningSpan.month =>
        more
            ? l10n.listeningStatsMoreMonth(time)
            : l10n.listeningStatsLessMonth(time),
      ListeningSpan.year when goesOn =>
        more
            ? l10n.listeningStatsMoreYearSoFar(time)
            : l10n.listeningStatsLessYearSoFar(time),
      ListeningSpan.year =>
        more
            ? l10n.listeningStatsMoreYear(time)
            : l10n.listeningStatsLessYear(time),
      _ =>
        more
            ? l10n.listeningStatsMoreDays(time, window.days)
            : l10n.listeningStatsLessDays(time, window.days),
    };
  }

  String _totals(ListeningSummary summary) => context.l10n.listeningStatsTotals(
    summary.plays,
    summary.tracks.length,
    summary.days.length,
  );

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
    final nothing = chart != null && chart.firstDay == null;
    return Scaffold(
      body: AppRefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: l10n.listeningStats),
            AppRefreshIndicator.sliver(),
            WideListSliverPadding(
              sliver: SliverList.list(
                children: [
                  if (value.hasError && !value.isLoading)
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
                    _nothing(context, recording: recording)
                  else if (chart == null) ...[
                    _periods(context),
                    _loading(context),
                  ] else
                    ..._loaded(context, chart),
                  const SizedBox(height: 24),
                  SettingsGroup(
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
                  const SizedBox(height: 24),
                ],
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
                ? _format('LLLL', _window.start)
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
    final selected = _selected == null || _selected! >= window.bars
        ? null
        : _selected;
    final listed = selected == null ? null : _listed;
    if (listed == null) {
      _lists = (summary: chart.summary, bar: null);
    } else if (ref.watch(listeningBarProvider(window.bar(listed))).value
        case final summary?) {
      _lists = (summary: summary, bar: listed);
    }
    final lists = _lists!;
    final song = selected == null ? null : chart.mostPlayed[selected];
    final comparison = _comparison(chart);
    final yearly = ref.watch(
      listeningRewindSpotlightProvider.select(
        (spotlight) => spotlight.value == ListeningRewindSpotlight.yearly,
      ),
    );
    final details = selected != null
        ? song == null
              ? l10n.listeningStatsNoMusic
              : l10n.listeningStatsMostly(song.title, _name(song))
        : chart.summary.milliseconds == 0
        ? l10n.listeningStatsNoMusic
        : comparison ??
              (chart.firstDay!.isAfter(_dayBefore(_today))
                  ? l10n.listeningStatsFirstDay
                  : _totals(chart.summary));
    final detailsStyle = Theme.of(context).textTheme.bodyLarge?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final figures = [
      _header(context, chart, selected),
      Padding(
        padding: const EdgeInsets.fromLTRB(_edge, 0, _edge, 0),
        child: _RollingTime(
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
      timeLabel: (milliseconds) => listeningTime(l10n, milliseconds),
      barLabel: (bar) => _barName(window, bar),
      coverShape: (bar) => _shapeOf(_name(chart.mostPlayed[bar]!)),
      plotHeight: _plotHeight(context),
    );
    return [
      LayoutBuilder(
        builder: (context, constraints) =>
            constraints.maxWidth <
                (MediaQuery.heightOf(context) < 480 ? 600 : _sideBySide)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [_periods(context), ...figures, bars],
              )
            : Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [_periods(context), ...figures],
                    ),
                  ),
                  Expanded(flex: 3, child: bars),
                ],
              ),
      ),
      if (chart.hasRewind)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: _RewindCard(
            // The year's own story through December and from its chart.
            year:
                yearly ||
                    window.byMonth &&
                        window.start.year == _today.year &&
                        chart.summary.plays > 0 &&
                        chart.summary.milliseconds >=
                            listeningRewindMinimumMilliseconds
                ? _today.year
                : null,
            songs: chart.summary.tracks,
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
                : _barName(window, lists.bar!, short: true),
          ),
        ),
        _artists(context, lists.summary),
      ],
      if (lists.summary.tracks.isNotEmpty)
        ..._songs(
          context,
          window,
          lists,
          totals: switch (lists.bar) {
            // The line under the time says it already.
            null => comparison == null ? null : _totals(lists.summary),
            _ when window.byMonth => _totals(lists.summary),
            // Songs only heard for a few seconds count as no play.
            _ when lists.summary.plays == 0 => null,
            _ => l10n.listeningRewindPlays(lists.summary.plays),
          },
        ),
    ];
  }

  static DateTime _dayBefore(DateTime day) =>
      DateTime(day.year, day.month, day.day - 1);

  /// What the figures are of, and the way to the windows beside it.
  Widget _header(BuildContext context, ListeningChart chart, int? selected) {
    final l10n = context.l10n;
    final window = chart.window;
    final first = chart.firstDay!;
    final label = selected == null
        ? _windowName(window)
        : _barName(window, selected);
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
    final artists =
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
                          clipper: SoftShapeClipper(_shapeOf(artist)),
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
    ListeningWindow window,
    ({ListeningSummary summary, int? bar}) lists, {
    required String? totals,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final longList = lists.summary.tracks.take(_longList).toList();
    final shown = _all ? longList : longList.take(_shortList).toList();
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
        ? _windowName(window)
        : _barName(window, lists.bar!, short: true);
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
                child: _SongRow(
                  total: total,
                  artist: _name(total.track),
                  time: listeningTime(l10n, total.milliseconds),
                  timeBelow: large,
                  first: index == 0,
                  last: index == shown.length - 1,
                  cacheWidth: cacheWidth,
                  onTap: songs.playFrom(total.track),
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

  Widget _nothing(BuildContext context, {required bool recording}) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final hasSongs = ref.watch(
      localLibraryProvider.select((s) => s.totalCount > 0),
    );
    return Column(
      children: [
        const SizedBox(height: 24),
        Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: settingsDrawingMaxWidth,
            ),
            child: ListeningGhostBars(
              today: _today,
              plotHeight: _plotHeight(context),
            ),
          ),
        ),
        const SizedBox(height: 28),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _edge),
          child: Column(
            children: [
              Text(
                recording
                    ? l10n.listeningStatsEmptyTitle
                    : l10n.listeningStatsRecordingOffTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  recording
                      ? l10n.listeningStatsFirstBar
                      : l10n.listeningStatsTurnOnHint,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (!recording || hasSongs) ...[
                const SizedBox(height: 20),
                AppActionButton(
                  onPressed: recording
                      ? _shuffle
                      : () => ref
                            .read(settingsProvider.notifier)
                            .setListeningStatisticsEnabled(true),
                  icon: Icon(
                    recording ? Icons.shuffle : Icons.insights_outlined,
                  ),
                  label: Text(
                    recording
                        ? l10n.nowPlayingShuffleLibrary
                        : l10n.listeningStatsTurnOn,
                  ),
                ),
              ],
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }
}

/// Clips to a [SoftShape] at any size.
class SoftShapeClipper extends CustomClipper<Path> {
  const SoftShapeClipper(this.shape);

  final SoftShape shape;

  @override
  Path getClip(Size size) => placePath(
    shape.path,
    size.width / 2,
    size.height / 2,
    size.shortestSide / 2,
  );

  @override
  bool shouldReclip(SoftShapeClipper old) => old.shape != shape;
}

/// A count that keeps up with the bars and never passes its goal.
class _CountCurve extends Curve {
  const _CountCurve();

  static const length = Duration(milliseconds: 900);

  @override
  double transformInternal(double t) => springAt(
    t * length.inMilliseconds / 1000,
    stiffness: 130,
    damping: .98,
  ).clamp(0, 1);
}

/// The page's figure, which counts to its next value. Its digits are large
/// and its units small, in whatever order the language sets them.
class _RollingTime extends StatelessWidget {
  const _RollingTime({required this.milliseconds});

  static final _digits = RegExp(r'\d+');

  final int milliseconds;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final roll = AppMotionSpec(
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : MotionPace.duration(_CountCurve.length),
      const _CountCurve(),
    );
    final style = Theme.of(context).textTheme.displayLarge?.copyWith(
      fontSize: 60,
      height: 1.1,
      letterSpacing: -2,
      fontWeight: FontWeight.w800,
    );
    final unit = style?.copyWith(
      fontSize: 31,
      letterSpacing: -.6,
      fontWeight: FontWeight.w700,
    );
    return Semantics(
      label: listeningTime(l10n, milliseconds),
      excludeSemantics: true,
      child: Container(
        // A long time gets smaller to fit, in a line that keeps its height.
        height: math.min(MediaQuery.textScalerOf(context).scale(60), 84) * 1.1,
        alignment: AlignmentDirectional.centerStart,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: milliseconds.toDouble()),
            duration: roll.duration,
            curve: roll.curve,
            builder: (context, value, _) {
              final near =
                  (value - milliseconds).abs() <
                  math.max(60000, milliseconds * .002);
              final text = listeningTime(
                l10n,
                near ? milliseconds : math.max(0, value.round()),
              );
              final spans = <TextSpan>[];
              text.splitMapJoin(
                _digits,
                onMatch: (match) {
                  spans.add(TextSpan(text: match[0]));
                  return '';
                },
                onNonMatch: (words) {
                  if (words.isNotEmpty) {
                    spans.add(TextSpan(text: words, style: unit));
                  }
                  return '';
                },
              );
              return Text.rich(
                TextSpan(children: spans),
                maxLines: 1,
                softWrap: false,
                // Even digits hold still while they count, and leave gaps
                // around a 1 once they stand.
                style: near
                    ? style
                    : style?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
              );
            },
          ),
        ),
      ),
    );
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

/// The way into Rewind, with covers of the songs heard most.
class _RewindCard extends StatelessWidget {
  const _RewindCard({required this.year, required this.songs});

  /// Opens that year's story at once; null asks for a period.
  final int? year;
  final List<ListeningTotal> songs;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final covers = <String>{
      for (final song in songs) ?song.track.artwork,
    }.take(3).toList();
    final cacheWidth = (56 * MediaQuery.devicePixelRatioOf(context)).ceil();
    const shapes = [SoftShape.cookie4, SoftShape.flower, SoftShape.sun];
    return ExpressivePressable(
      onTap: () => year == null
          ? showListeningRewind(context)
          : openListeningRewind(context, ListeningRewindPeriod.year),
      color: colors.primaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: context.tokens.borderRadiusCard,
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 14, 14, 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    year == null
                        ? l10n.listeningRewind
                        : l10n.listeningRewindYearTitle('$year'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    year == null
                        ? l10n.listeningRewindDescription
                        : l10n.listeningRewindYearBanner,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
            if (covers.isNotEmpty) ...[
              const SizedBox(width: 12),
              ExcludeSemantics(
                child: SizedBox(
                  width: 56 + (covers.length - 1) * 30,
                  height: 56,
                  child: Stack(
                    children: [
                      for (final (index, cover) in covers.indexed)
                        PositionedDirectional(
                          start: index * 30,
                          child: SizedBox.square(
                            dimension: 56,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ClipPath(
                                  clipper: SoftShapeClipper(shapes[index]),
                                  child: ColoredBox(
                                    color: colors.primaryContainer,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: ClipPath(
                                    clipper: SoftShapeClipper(shapes[index]),
                                    child: PlayerArtwork(
                                      artUri: cover,
                                      colorScheme: colors,
                                      cacheWidth: cacheWidth,
                                      iconSize: 20,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
