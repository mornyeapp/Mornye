import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/providers/listening_statistics_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_bars.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_choice.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_foot.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_head.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_lists.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_panel.dart';
import 'package:mornye/screens/listening_statistics/listening_nothing.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/riding_cover.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_spans.dart';
import 'package:mornye/utils/adaptive_layout.dart' show detailHeaderEdgeInset;
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart'
    show desktopNarrowBreakpoint;
import 'package:mornye/widgets/desktop/desktop_selection.dart'
    show isContextMenuKey;
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show
        desktopOwnTitleBarFor,
        desktopTitleBarHeightFor,
        desktopTitleBarInContentFor;
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart'
    show LoadedSliverFadeIn;
import 'package:mornye/widgets/played_songs_actions.dart';

/// Listening statistics on a Material computer: one wide chart is the page,
/// and the figure, the artists and the songs always speak about what is
/// chosen in it.
class ListeningDeskPage extends ConsumerStatefulWidget {
  const ListeningDeskPage({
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
  ConsumerState<ListeningDeskPage> createState() => _ListeningDeskPageState();
}

class _ListeningDeskPageState extends ConsumerState<ListeningDeskPage> {
  /// How long the lists wait for a pointer that goes along the bars.
  static const _listsPace = Duration(milliseconds: 130);

  /// The most songs the menu of a span plays or saves.
  static const _menuSongs = 100;

  final _choice = DeskChoice();
  final _listed = ValueNotifier<BarSpan?>(null);
  final _outlines = ArtistOutlines();
  final _bars = GlobalKey<DeskBarsState>();
  final _pageFocus = FocusNode(debugLabel: 'listening statistics');
  final _chartFocus = FocusNode(debugLabel: 'listening chart');
  final _scroll = ScrollController();

  DateTime _today = ListeningDeskPage.debugNow();
  late ListeningWindow _window = ListeningWindow.week(_today);

  /// The last window read, which stays until the next one is.
  ListeningSpans? _spans;
  bool _failed = false;
  ProviderSubscription<AsyncValue<ListeningSpans>>? _reading;
  Timer? _listTimer;

  /// The month opened last, whose name stays while its button leaves.
  DateTime _month = ListeningDeskPage.debugNow();

  @override
  void initState() {
    super.initState();
    _choice.addListener(_followLists);
    _read();
  }

  @override
  void dispose() {
    _listTimer?.cancel();
    _choice.dispose();
    _listed.dispose();
    _pageFocus.dispose();
    _chartFocus.dispose();
    _scroll.dispose();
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
    final window = spans.chart.window;
    final again = window == _spans?.chart.window;
    _spans = spans;
    if (again) return;
    _listTimer?.cancel();
    _choice.reset(math.min(window.bars - 1, window.barOf(_today)));
    _listed.value = null;
  }

  void _show(ListeningWindow window) {
    if (window == _window) {
      _choice.letGo();
      return;
    }
    setState(() {
      _today = ListeningDeskPage.debugNow();
      _window = window;
      if (window.span == ListeningSpan.month) _month = window.start;
      _choice.reset(_choice.last);
    });
    _read();
  }

  void _choosePeriod(ListeningSpan span) {
    final month = _window.span == ListeningSpan.month;
    switch (span) {
      case ListeningSpan.week:
        _show(ListeningWindow.week(ListeningDeskPage.debugNow()));
      case ListeningSpan.thirtyDays:
        _show(ListeningWindow.thirtyDays(ListeningDeskPage.debugNow()));
      case ListeningSpan.year:
        _show(
          ListeningWindow.year(
            month || _window.byMonth
                ? _window.start.year
                : ListeningDeskPage.debugNow().year,
          ),
        );
      case ListeningSpan.month:
        _choice.letGo();
    }
  }

  void _openMonth(int bar) {
    final chart = _spans?.chart;
    if (chart == null || !chart.window.byMonth || chart.bars[bar] == 0) return;
    _show(ListeningWindow.month(chart.window.start.year, bar + 1));
  }

  Future<void> _refresh() async {
    final latest = _choice.kept == null && _window.contains(_today);
    final now = ListeningDeskPage.debugNow();
    final last = _window;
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
    await ref.read(listeningSpansProvider(_window).future);
  }

  /// The lists come a moment after a pointer that goes along the bars, and
  /// at once with a click or a key.
  void _followLists() {
    final shown = _choice.shown;
    _listTimer?.cancel();
    if (_listed.value == shown) return;
    if (_choice.kept != null && !_choice.dragging) {
      _listed.value = shown;
    } else {
      _listTimer = Timer(_listsPace, () => _listed.value = _choice.shown);
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    final chart = _spans?.chart;
    if (event is KeyUpEvent || chart == null || chart.firstDay == null) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final focus = FocusManager.instance.primaryFocus;
    final onChart = focus == _pageFocus || focus == _chartFocus;
    if (onChart && isContextMenuKey(event)) {
      if (_choice.kept case final kept?) {
        _menu(kept, _bars.currentState!.placeOf(kept));
        return KeyEventResult.handled;
      }
    }
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final widen = keyboard.isShiftPressed;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1:
        _choosePeriod(ListeningSpan.week);
      case LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2:
        _choosePeriod(ListeningSpan.thirtyDays);
      case LogicalKeyboardKey.digit3 || LogicalKeyboardKey.numpad3:
        _choosePeriod(ListeningSpan.year);
      case LogicalKeyboardKey.arrowLeft:
        _choice.step(-1, widen: widen);
      case LogicalKeyboardKey.arrowRight:
        _choice.step(1, widen: widen);
      case LogicalKeyboardKey.home:
        _choice.keep(0);
      case LogicalKeyboardKey.end:
        _choice.keep(_choice.last);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter
          when onChart && _choice.single != null && chart.window.byMonth:
        _openMonth(_choice.single!);
      case LogicalKeyboardKey.escape when _choice.kept != null:
        _choice.letGo();
      case LogicalKeyboardKey.escape when _window.span == ListeningSpan.month:
        _show(ListeningWindow.year(_window.start.year));
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// What can be done with the bars of [span].
  Future<void> _menu(BarSpan span, Offset position) async {
    final spans = _spans!;
    final window = spans.chart.window;
    final words = ListeningWords.of(context, _today);
    final l10n = context.l10n;
    final summary = spans.of(span.from, span.to);
    final heard = summary.milliseconds > 0;
    // The page goes on speaking about it while its menu is open.
    _choice.hold(span);
    try {
      final songs = await PlayedSongsList.find(
        ref,
        summary.tracks.take(_menuSongs).toList(),
      );
      if (!mounted) return;
      final one = span.from == span.to;
      final name = words.span(window, span.from, span.to);
      final play = window.byMonth
          ? one
                ? l10n.listeningStatsPlayMonth(name)
                : l10n.listeningStatsPlayMonths
          : !one
          ? l10n.listeningStatsPlayDays
          : calendarDay(window.bar(span.from).start) == calendarDay(_today)
          ? l10n.listeningStatsPlayToday
          : l10n.listeningStatsPlayDay;
      final playlist =
          '${l10n.listeningStatsTopTracks} · '
          '${words.span(window, span.from, span.to, short: true)}';
      await showContextMenu(
        context,
        position: position,
        groups: [
          if (heard)
            [
              ContextMenuAction(
                icon: Icons.play_arrow,
                label: play,
                onSelected: songs.ready
                    ? () => unawaited(songs.playAll())
                    : null,
              ),
              ContextMenuAction(
                icon: Icons.playlist_add,
                label: l10n.homeMixSaveAsPlaylist,
                onSelected: songs.ready
                    ? () => unawaited(songs.save(context, playlist))
                    : null,
              ),
              if (window.byMonth && one)
                ContextMenuAction(
                  icon: Icons.bar_chart,
                  label: l10n.listeningStatsSeeMonth(name),
                  onSelected: () => _openMonth(span.from),
                ),
            ],
          [
            ContextMenuAction(
              icon: Icons.copy,
              label: l10n.trackOptionCopy,
              onSelected: () {
                unawaited(
                  Clipboard.setData(
                    ClipboardData(
                      text: '$name: ${words.time(summary.milliseconds)}',
                    ),
                  ),
                );
                showAppSnackBar(context, content: Text(l10n.songCopied));
              },
            ),
          ],
        ],
      );
    } finally {
      if (mounted) _choice.hold(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recording = ref.watch(
      settingsProvider.select((s) => s.listeningStatisticsEnabled),
    );
    final periods = ref.watch(listeningRewindPeriodsProvider);
    final spans = _spans;
    final failed = _failed;
    // Everything comes at once, the Rewind too.
    final loading =
        !failed && (spans == null || !periods.hasValue && !periods.hasError);
    final surface = Theme.of(context).scaffoldBackgroundColor;
    return Scaffold(
      body: Focus(
        focusNode: _pageFocus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: AppRefreshIndicator(
          onRefresh: _refresh,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final scale = math.max(
                1.0,
                MediaQuery.textScalerOf(context).scale(14) / 14,
              );
              final edge = width / scale < 560 ? 16.0 : 24.0;
              final form = width / scale < 560
                  ? DeskForm.narrow
                  : (width - edge * 2) / scale <= 860
                  ? DeskForm.compact
                  : DeskForm.wide;
              return Stack(
                children: [
                  CustomScrollView(
                    controller: _scroll,
                    slivers: [
                      SliverToBoxAdapter(
                        child: _title(
                          context,
                          form,
                          edge,
                          width,
                          loading || failed || spans?.chart.firstDay == null
                              ? const []
                              : periods.value ?? const [],
                        ),
                      ),
                      AppRefreshIndicator.sliver(),
                      LoadedSliverFadeIn(
                        key: const ValueKey('listening-chart-state'),
                        loading: loading,
                        sliver: SliverToBoxAdapter(
                          child: failed
                              ? Padding(
                                  padding: EdgeInsets.all(edge),
                                  child: ErrorCard(
                                    error: context.l10n.listeningStatsLoadError,
                                    colorScheme: Theme.of(context).colorScheme,
                                    onRetry: () => ref.invalidate(
                                      listeningChartProvider(_window),
                                    ),
                                  ),
                                )
                              : loading
                              ? DeskPanelSkeleton(edge: edge)
                              : _content(
                                  context,
                                  spans!,
                                  form,
                                  edge,
                                  width,
                                  periods.value ?? const [],
                                  recording: recording,
                                ),
                        ),
                      ),
                      const NavBarSliverSpacer(),
                    ],
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 44,
                    child: IgnorePointer(
                      child: RepaintBoundary(
                        child: CustomPaint(painter: _TopFade(_scroll, surface)),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _title(
    BuildContext context,
    DeskForm form,
    double edge,
    double width,
    List<ListeningRewindPeriod> periods,
  ) {
    final narrow = form == DeskForm.narrow;
    final theme = Theme.of(context);
    final row = desktopTitleBarHeightFor(context);
    // A narrow window already sets the page under its title bar.
    final top = desktopOwnTitleBarFor(context)
        ? row + 4
        : !desktopTitleBarInContentFor(context)
        ? 16.0
        : MediaQuery.widthOf(context) < desktopNarrowBreakpoint
        ? 8.0
        : row;
    final button = DeskRewindButton.heightOf(context, card: false);
    return Padding(
      padding: EdgeInsets.only(top: math.max(0, top - 2)),
      child: SizedBox(
        height: math.max(
          button,
          MediaQuery.textScalerOf(context).scale(narrow ? 26 : 32) * 1.25,
        ),
        child: Row(
          children: [
            // The circle, 4 inside its target, is in line with all below it.
            SizedBox(width: edge - detailHeaderEdgeInset(context) - 4),
            const BarBackButton(),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  context.l10n.listeningStats,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: narrow ? 26 : 32,
                    height: 1.25,
                    letterSpacing: narrow ? -.5 : -.8,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            if (!narrow && periods.isNotEmpty) ...[
              const SizedBox(width: 16),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width * .46),
                child: DeskArrival(child: DeskRewindButton(periods: periods)),
              ),
            ],
            SizedBox(width: edge),
          ],
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    ListeningSpans spans,
    DeskForm form,
    double edge,
    double width,
    List<ListeningRewindPeriod> periods, {
    required bool recording,
  }) {
    final narrow = form == DeskForm.narrow;
    final height = MediaQuery.heightOf(context);
    final plot = narrow
        ? (height * .27).clamp(150.0, 240.0)
        : math.max(140.0, 226 + (height - 800) * .56).roundToDouble();
    final nothing = spans.chart.firstDay == null;
    final foot = Padding(
      padding: EdgeInsets.fromLTRB(edge, 24, edge, 24),
      child: DeskFoot(
        recording: recording,
        stacked: narrow,
        canClear: !nothing,
        onRecording: widget.clearing
            ? null
            : ref.read(settingsProvider.notifier).setListeningStatisticsEnabled,
        onClear: widget.clearing ? null : widget.onClear,
      ),
    );
    if (nothing) {
      return Column(
        children: [
          ListeningNothing(
            today: _today,
            recording: recording,
            plotHeight: plot,
            maxBarWidth: 110,
            edge: edge,
            onLook: () => ref.invalidate(listeningChartProvider(_window)),
          ),
          foot,
        ],
      );
    }
    final words = ListeningWords.of(context, _today);
    final chart = spans.chart;
    final window = _window;
    final year = window.span == ListeningSpan.month || window.byMonth
        ? window.start.year
        : _today.year;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RepaintBoundary(
          child: DeskPanel(
            spans: spans,
            choice: _choice,
            words: words,
            form: form,
            edge: edge,
            width: width,
            periods: (width) => DeskPeriods(
              selected: window.span,
              year: year,
              month: words.format('LLLL', _month),
              width: width,
              onSelected: _choosePeriod,
            ),
            arrows: DeskArrows(
              onEarlier: chart.firstDay!.isBefore(window.start)
                  ? () => _show(window.step(-1))
                  : null,
              onLater: window.end.isAfter(_today)
                  ? null
                  : () => _show(window.later(ListeningDeskPage.debugNow())),
            ),
            onOpenMonth: _openMonth,
          ),
        ),
        const SizedBox(height: 16),
        DeskBars(
          key: _bars,
          spans: spans,
          choice: _choice,
          words: words,
          outlines: _outlines,
          plotHeight: plot,
          edge: edge,
          focusNode: _chartFocus,
          onOpenMonth: _openMonth,
          onMenu: _menu,
        ),
        if (narrow && periods.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
            child: DeskRewindButton(periods: periods, card: true),
          ),
        SizedBox(height: narrow ? 16 : 8),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: edge),
          child: RepaintBoundary(
            child: ValueListenableBuilder(
              valueListenable: _listed,
              builder: (context, span, _) => DeskLists(
                spans: spans,
                // A window that just came in is shown whole until it is asked.
                span: span == null || span.to >= spans.cells.length
                    ? null
                    : span,
                words: words,
                outlines: _outlines,
                form: form,
                width: width - edge * 2,
              ),
            ),
          ),
        ),
        foot,
      ],
    );
  }
}

/// Lets what scrolls up fade under the top of the window.
class _TopFade extends CustomPainter {
  _TopFade(this.scroll, this.color) : super(repaint: scroll);

  final ScrollController scroll;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (!scroll.hasClients) return;
    final shown = ((scroll.offset - 4) / 24).clamp(0.0, 1.0);
    if (shown == 0) return;
    final area = Offset.zero & size;
    canvas.drawRect(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [.6, 1],
          colors: [
            color.withValues(alpha: shown),
            color.withValues(alpha: 0),
          ],
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_TopFade old) =>
      old.scroll != scroll || old.color != color;
}
