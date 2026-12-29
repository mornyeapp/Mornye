import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/listening_statistics_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/mornye/all_songs_page.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_chart_view.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_head.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_lists.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_shares.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_states.dart';
import 'package:mornye/screens/listening_statistics/mornye/period_switch.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_spans.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart' show slidePageRoute;
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart'
    show LoadedSliverFadeIn;
import 'package:mornye/widgets/played_song_menu.dart' show ListeningStretch;

/// Listening statistics in the Mornye style: one chart of who filled each
/// day, and a figure, songs and artists that speak about what is picked in it.
class MornyeListeningPage extends ConsumerStatefulWidget {
  const MornyeListeningPage({
    super.key,
    required this.clearing,
    required this.onClear,
  });

  final bool clearing;
  final VoidCallback onClear;

  /// The clock, which a test can set to another day.
  @visibleForTesting
  static DateTime Function() debugNow = DateTime.now;

  @override
  ConsumerState<MornyeListeningPage> createState() =>
      _MornyeListeningPageState();
}

class _MornyeListeningPageState extends ConsumerState<MornyeListeningPage> {
  /// How long the lists wait for a finger that walks along the bars.
  static const _listsPace = Duration(milliseconds: 130);

  static const _spanOrder = [
    ListeningSpan.week,
    ListeningSpan.thirtyDays,
    ListeningSpan.year,
  ];

  final _choice = ListeningChoice();

  /// What the lists show, a moment behind the choice.
  final _listed = ValueNotifier<(int?, int?)>((null, null));
  final _pageFocus = FocusNode(debugLabel: 'listening statistics');
  final _chartFocus = FocusNode(debugLabel: 'listening chart');

  DateTime _today = MornyeListeningPage.debugNow();
  late ListeningWindow _window = ListeningWindow.week(_today);

  /// The last window read, which stays until the next one is.
  ListeningShares? _shares;
  bool _failed = false;
  ProviderSubscription<AsyncValue<ListeningSpans>>? _reading;
  Timer? _listTimer;

  /// Set by the keys, which go on along the bars of the next window.
  int? _enterFrom;

  /// The windows beside the shown one, in its colors.
  final _besides = <int, ListeningShares>{};

  @override
  void initState() {
    super.initState();
    _choice.both.addListener(_followLists);
    _read();
  }

  @override
  void dispose() {
    _listTimer?.cancel();
    _choice.dispose();
    _listed.dispose();
    _pageFocus.dispose();
    _chartFocus.dispose();
    super.dispose();
  }

  void _read() {
    _reading?.close();
    _reading = ref.listenManual(listeningSpansProvider(_window), (_, next) {
      if (next.isLoading) return;
      setState(() {
        _failed = next.hasError;
        if (next.value case final spans? when !next.hasError) _take(spans);
      });
    }, fireImmediately: true);
  }

  void _take(ListeningSpans spans) {
    final old = _shares;
    if (identical(old?.spans, spans)) return;
    final shares = _colored(spans);
    _shares = shares;
    _besides.clear();
    final window = shares.spans.chart.window;
    final share = _choice.share.value;
    if (share != null &&
        (!shares.isHeard(share) || old?.names[share] != shares.names[share])) {
      _choice.share.value = null;
    }
    if (window == old?.spans.chart.window) return;
    _choice.pointed.value = null;
    final last = ListeningChartView.lastBar(window, _today);
    _choice.bar.value = switch (_enterFrom) {
      null => null,
      < 0 => last,
      _ => 0,
    };
    _enterFrom = null;
    _listNow();
  }

  /// [spans] with the colors its artists already have on the page.
  ListeningShares _colored(ListeningSpans spans) => ListeningShares.of(
    spans,
    kept: _shares?.names ?? const [null, null, null],
  );

  void _show(ListeningWindow window) {
    if (window == _window) return;
    setState(() {
      _today = MornyeListeningPage.debugNow();
      _window = window;
    });
    _read();
  }

  void _choosePeriod(int index) {
    final now = MornyeListeningPage.debugNow();
    if (_spanOrder[index] == _window.span) {
      _letGo();
      return;
    }
    _show(switch (_spanOrder[index]) {
      ListeningSpan.week => ListeningWindow.week(now),
      ListeningSpan.thirtyDays => ListeningWindow.thirtyDays(now),
      _ => ListeningWindow.year(now.year),
    });
  }

  void _letGo() {
    _choice.bar.value = null;
    _choice.share.value = null;
  }

  /// The window [by] the shown one, or null past the first and last day.
  ListeningWindow? _beside(int by) {
    final chart = _shares?.spans.chart;
    final first = chart?.firstDay;
    if (chart == null || first == null) return null;
    final window = chart.window;
    if (by < 0) return first.isBefore(window.start) ? window.step(-1) : null;
    return window.end.isAfter(_today) ? null : window.later(_today);
  }

  void _page(int by) {
    final window = _beside(by);
    // One at a time: the next one starts from what is on the screen.
    if (window != null && _window == _shares?.spans.chart.window) {
      _show(window);
    }
  }

  ListeningShares? _besideShares(int by) {
    final window = _beside(by);
    if (window == null) return null;
    final spans = ref.watch(listeningSpansProvider(window)).value;
    if (spans == null) return null;
    final known = _besides[by];
    return identical(known?.spans, spans)
        ? known
        : _besides[by] = _colored(spans);
  }

  void _followLists() {
    _listTimer?.cancel();
    _listTimer = Timer(_listsPace, _listNow);
  }

  void _listNow() {
    _listTimer?.cancel();
    _listed.value = (_choice.bar.value, _choice.share.value);
  }

  Future<void> _refresh() async {
    final now = MornyeListeningPage.debugNow();
    final last = _window;
    final latest = _window.contains(_today);
    setState(() {
      _today = now;
      // The last days read before midnight end today after it.
      if (latest) {
        _window = switch (_window.span) {
          ListeningSpan.week => ListeningWindow.week(now),
          ListeningSpan.thirtyDays => ListeningWindow.thirtyDays(now),
          _ => _window,
        };
      }
    });
    ref.invalidate(listeningChartProvider);
    listeningRewindProviders.forEach(ref.invalidate);
    if (_window != last) _read();
    try {
      await ref.read(listeningSpansProvider(_window).future);
    } catch (_) {
      // The page itself says that it could not be read.
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final shares = _shares;
    final keyboard = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        shares == null ||
        shares.spans.chart.firstDay == null ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _step(rtl ? 1 : -1);
      case LogicalKeyboardKey.arrowRight:
        _step(rtl ? -1 : 1);
      case LogicalKeyboardKey.escape when _choice.bar.value != null:
        _choice.bar.value = null;
      case LogicalKeyboardKey.escape when _choice.share.value != null:
        _choice.share.value = null;
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _step(int by) {
    final last = ListeningChartView.lastBar(
      _shares!.spans.chart.window,
      _today,
    );
    final bar = _choice.bar.value;
    final to = bar == null ? (by < 0 ? last : 0) : bar + by;
    if (to >= 0 && to <= last) {
      _choice.bar.value = to;
    } else if (_beside(by) != null) {
      _enterFrom = by;
      _page(by);
    }
  }

  void _openAll(
    ListeningWords words,
    String period,
    ListeningStretch stretch,
    List<ListeningTotal> all,
  ) {
    unawaited(
      Navigator.of(context).push(
        slidePageRoute<void>(
          page: ListeningAllSongsPage(
            songs: all.take(ListeningSongs.longList).toList(),
            period: period,
            stretch: stretch,
            today: _today,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recording = ref.watch(
      settingsProvider.select((s) => s.listeningStatisticsEnabled),
    );
    final periods = ref.watch(listeningRewindPeriodsProvider);
    final shares = _shares;
    final failed = _failed;
    // Everything comes at once, the Rewind too.
    final loading =
        !failed && (shares == null || !periods.hasValue && !periods.hasError);
    final empty = !failed && !loading && shares!.spans.chart.firstDay == null;
    return Scaffold(
      body: Focus(
        focusNode: _pageFocus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: AppRefreshIndicator(
          onRefresh: _refresh,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final look = ListeningLook.of(context, constraints.maxWidth);
              final l10n = context.l10n;
              final switches = PeriodSwitch(
                look: look,
                labels: [
                  l10n.listeningStatsDays(7),
                  l10n.listeningStatsDays(30),
                  '${_window.byMonth ? _window.start.year : _today.year}',
                ],
                selected: _spanOrder.indexOf(_window.span),
                onSelected: _choosePeriod,
              );
              final title = l10n.listeningStats;
              final onTitle = empty
                  ? null
                  : PeriodSwitch.roomBeside(context, title, look);
              return CustomScrollView(
                slivers: [
                  AppSliverHeader.page(
                    title: title,
                    titleTrailing: onTitle == null || look.desk
                        ? null
                        : PeriodSwitchOnTitle(look: look, child: switches),
                    titleTrailingWidth: look.desk ? null : onTitle,
                    desktopCenter: onTitle == null || !look.desk
                        ? null
                        : SizedBox(width: onTitle, child: switches),
                  ),
                  AppRefreshIndicator.sliver(),
                  if (onTitle == null && !empty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        look.edge,
                        look.desk ? 8 : 0,
                        look.edge,
                        0,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: PeriodSwitchRow(child: switches),
                      ),
                    ),
                  LoadedSliverFadeIn(
                    key: const ValueKey('listening-chart-state'),
                    loading: loading,
                    sliver: SliverToBoxAdapter(
                      child: failed
                          ? _failure(look)
                          : loading
                          ? _skeleton(look)
                          : empty
                          ? _empty(look, recording: recording)
                          : _content(context, look, shares!),
                    ),
                  ),
                  const NavBarSliverSpacer(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// The chart and the songs, beside each other in a wide pane.
  Widget _top(ListeningLook look, Widget chart, Widget songs) => Padding(
    padding: EdgeInsets.symmetric(horizontal: look.edge),
    child: look.columns
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: look.chart, child: chart),
              SizedBox(width: look.gutter),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: songs,
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              chart,
              Padding(padding: const EdgeInsets.only(top: 18), child: songs),
            ],
          ),
  );

  Widget _skeleton(ListeningLook look) => _top(
    look,
    ListeningChartSkeleton(look: look, window: _window),
    ListeningSongsSkeleton(look: look),
  );

  Widget _foot(ListeningLook look, {required bool canClear}) => Padding(
    padding: EdgeInsets.fromLTRB(look.edge, 32, look.edge, 0),
    child: ListeningFoot(
      look: look,
      canClear: canClear,
      clearing: widget.clearing,
      onClear: widget.onClear,
    ),
  );

  Widget _failure(ListeningLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        // The card brings 4 of its own.
        padding: EdgeInsets.fromLTRB(look.edge - 4, 16, look.edge - 4, 0),
        child: ErrorCard(
          error: context.l10n.listeningStatsLoadError,
          colorScheme: Theme.of(context).colorScheme,
          onRetry: () => ref.invalidate(listeningChartProvider(_window)),
        ),
      ),
      _foot(look, canClear: true),
    ],
  );

  Widget _empty(ListeningLook look, {required bool recording}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: EdgeInsets.symmetric(horizontal: look.edge),
        child: ListeningEmpty(
          recording: recording,
          onLook: () => ref.invalidate(listeningChartProvider),
        ),
      ),
      _foot(look, canClear: false),
    ],
  );

  Widget _content(
    BuildContext context,
    ListeningLook look,
    ListeningShares shares,
  ) {
    final l10n = context.l10n;
    final words = ListeningWords.of(context, _today);
    final window = shares.spans.chart.window;
    final earlier = _besideShares(-1);
    final later = _besideShares(1);
    final chart = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListeningHead(
          shares: shares,
          choice: _choice,
          look: look,
          words: words,
          onEarlier: _beside(-1) == null ? null : () => _page(-1),
          onLater: _beside(1) == null ? null : () => _page(1),
        ),
        ListeningChartView(
          shares: shares,
          earlier: earlier,
          later: later,
          choice: _choice,
          look: look,
          words: words,
          focusNode: _chartFocus,
          onPage: _page,
        ),
        // The entries reach past the column, so their words stand on its edge.
        OverflowBox(
          fit: OverflowBoxFit.deferToChild,
          minWidth: look.chart + ListeningLegend.bleed * 2,
          maxWidth: look.chart + ListeningLegend.bleed * 2,
          child: RepaintBoundary(
            child: ListeningLegend(
              shares: shares,
              choice: _choice,
              look: look,
              words: words,
            ),
          ),
        ),
      ],
    );
    final songs = ValueListenableBuilder(
      valueListenable: _listed,
      builder: (context, listed, _) {
        final (bar, share) = _valid(listed, shares);
        final all = shares.songs(bar: bar, share: share);
        final when = bar == null
            ? words.window(window)
            : words.bar(window, bar);
        final period = share == null
            ? when
            : '${shareName(words, shares, share)} · $when';
        final days = bar == null ? null : window.bar(bar);
        final stretch = (
          start: days?.start ?? window.start,
          end: days?.end ?? window.end,
          name: when,
        );
        return ListeningSongs(
          songs: all,
          // Its height stays, so that nothing below moves under a finger.
          rows: math.min(look.songs, shares.songs().length),
          period: period,
          stretch: stretch,
          look: look,
          words: words,
          onOpenAll: () => _openAll(words, period, stretch, all),
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _top(look, chart, songs),
        if (shares.artists().isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(look.edge, 26, look.edge, 8),
            child: ListeningHeading(
              title: l10n.listeningStatsTopArtists,
              look: look,
            ),
          ),
          ValueListenableBuilder(
            valueListenable: _listed,
            builder: (context, listed, _) {
              final (bar, _) = _valid(listed, shares);
              return ListeningArtists(
                artists: shares.artists(bar: bar),
                artwork: shares.summary(null).artistArtwork,
                look: look,
                words: words,
              );
            },
          ),
        ],
        ListeningRewindStrip(
          margin: EdgeInsets.fromLTRB(look.edge, 26, look.edge, 0),
          heading: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ListeningHeading(title: l10n.listeningRewind, look: look),
          ),
        ),
        _foot(look, canClear: true),
      ],
    );
  }

  /// The lists are a moment behind, also when another window is shown.
  (int?, int?) _valid((int?, int?) listed, ListeningShares shares) {
    final (bar, share) = listed;
    return (
      bar != null && bar < shares.spans.chart.window.bars ? bar : null,
      share != null && shares.isHeard(share) ? share : null,
    );
  }
}
