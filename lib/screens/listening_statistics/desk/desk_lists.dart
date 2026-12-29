import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_artists.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_choice.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_head.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_songs.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/riding_cover.dart';
import 'package:mornye/services/listening_spans.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/played_song_menu.dart' show ListeningStretch;
import 'package:mornye/widgets/played_songs_actions.dart';

/// How a computer's page is set, by the room it has.
enum DeskForm {
  /// Everything beside each other.
  wide,

  /// The same with fewer columns.
  compact,

  /// One under the other, in the phone's order.
  narrow,
}

/// The top artists and songs of the bars chosen, beside each other or, in a
/// narrow window, one under the other. They keep the room of the whole
/// window, so nothing below them moves while the pointer goes along the bars.
class DeskLists extends ConsumerStatefulWidget {
  const DeskLists({
    super.key,
    required this.spans,
    required this.span,
    required this.words,
    required this.outlines,
    required this.form,
    required this.width,
  });

  final ListeningSpans spans;

  /// The bars the lists are of, or null for the whole window.
  final BarSpan? span;
  final ListeningWords words;
  final ArtistOutlines outlines;
  final DeskForm form;
  final double width;

  /// How many songs show at first, and how many the list and Play reach to.
  static const shortList = 5;
  static const longList = 20;

  @override
  ConsumerState<DeskLists> createState() => _DeskListsState();
}

class _DeskListsState extends ConsumerState<DeskLists> {
  bool _all = false;

  @override
  void didUpdateWidget(DeskLists old) {
    super.didUpdateWidget(old);
    if (old.spans.chart.window != widget.spans.chart.window) _all = false;
  }

  String get _period {
    final window = widget.spans.chart.window;
    final span = widget.span;
    return span == null
        ? widget.words.window(window)
        : widget.words.span(window, span.from, span.to, short: true);
  }

  ListeningStretch get _stretch {
    final window = widget.spans.chart.window;
    final span = widget.span;
    return (
      start: span == null ? window.start : window.bar(span.from).start,
      end: span == null ? window.end : window.bar(span.to).end,
      name: _period,
    );
  }

  Widget _heading(BuildContext context, String title, {bool named = false}) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Text.rich(
        TextSpan(
          text: title,
          children: [
            if (named && widget.span != null)
              TextSpan(
                text: ' · $_period',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
          ],
        ),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: _headingStyle(theme),
      ),
    );
  }

  static TextStyle _headingStyle(ThemeData theme) =>
      theme.textTheme.titleLarge!.copyWith(
        fontSize: 20,
        height: 1.3,
        letterSpacing: -.2,
        fontWeight: FontWeight.w700,
      );

  String? _totals(ListeningSummary summary) {
    if (summary.plays == 0) return null;
    final span = widget.span;
    final l10n = context.l10n;
    return span != null &&
            span.from == span.to &&
            !widget.spans.chart.window.byMonth
        ? l10n.listeningRewindPlays(summary.plays)
        : l10n.listeningStatsPlaysOnDays(summary.plays, summary.days.length);
  }

  @override
  Widget build(BuildContext context) {
    final span = widget.span;
    final whole = widget.spans.chart.summary;
    final summary = span == null ? whole : widget.spans.of(span.from, span.to);
    final narrow = widget.form == DeskForm.narrow;
    final perRow = widget.form == DeskForm.wide ? 4 : 3;
    final width = widget.width;
    final artistsWidth = narrow
        ? width
        : (width * (widget.form == DeskForm.wide ? .455 : .44)).roundToDouble();
    final artists = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: _headingHeight(context),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            // Days without music have no lists to head.
            child: DeskReveal(
              visible: summary.tracks.isNotEmpty,
              from: 1,
              child: _heading(
                context,
                context.l10n.listeningStatsTopArtists,
                named: true,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: whole.artists.length > perRow
                ? DeskArtists.heightOf(context, artistsWidth, perRow)
                : 0,
          ),
          child: DeskArtists(
            summary: summary,
            words: widget.words,
            outlines: widget.outlines,
            width: artistsWidth,
            perRow: perRow,
          ),
        ),
      ],
    );
    final songs = _songs(context, summary, whole);
    return narrow
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [artists, const SizedBox(height: 16), songs],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: artistsWidth, child: artists),
              const SizedBox(width: 36),
              Expanded(child: songs),
            ],
          );
  }

  double _headingHeight(BuildContext context) =>
      math.max(40, MediaQuery.textScalerOf(context).scale(20) * 1.3 + 8);

  Widget _songs(
    BuildContext context,
    ListeningSummary summary,
    ListeningSummary whole,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final long = summary.tracks.take(DeskLists.longList).toList();
    final shown = _all ? long : long.take(DeskLists.shortList).toList();
    // The buttons and a row play the whole list, shown or not.
    final songs = PlayedSongsList.watch(ref, long);
    final form = switch (widget.form) {
      DeskForm.wide => DeskSongForm.columns,
      DeskForm.compact => DeskSongForm.lines,
      DeskForm.narrow => DeskSongForm.narrow,
    };
    final rows = math.min(whole.tracks.length, DeskLists.shortList);
    final totals = _totals(summary);
    final tall = math.max(
      36.0,
      MediaQuery.textScalerOf(context).scale(14) * 1.4 + 14,
    );
    // Offered but not ready lasts for the few frames of a lookup. The buttons
    // keep their colours through it, or they would blink with every bar.
    void waiting() {}
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _headingHeight(context),
          child: Row(
            children: [
              Expanded(
                child: DeskReveal(
                  visible: summary.tracks.isNotEmpty,
                  from: 1,
                  child: _HeadingTotals(
                    title: TextSpan(
                      text: l10n.listeningStatsTopTracks,
                      style: _headingStyle(theme),
                    ),
                    heading: _heading(context, l10n.listeningStatsTopTracks),
                    totals: [
                      ?totals,
                      if (summary.plays > 0)
                        l10n.listeningRewindPlays(summary.plays),
                    ],
                  ),
                ),
              ),
              if (songs.offered) ...[
                const SizedBox(width: 12),
                SizedBox(
                  height: tall,
                  child: AppActionButton(
                    onPressed: songs.ready
                        ? () => unawaited(songs.playAll())
                        : waiting,
                    style: FilledButton.styleFrom(
                      minimumSize: Size(0, tall),
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        12,
                        0,
                        16,
                        0,
                      ),
                    ),
                    icon: const AppIcon(Icons.play_arrow),
                    label: Text(l10n.tooltipPlay),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox.square(
                  dimension: DeskKeptActions.height,
                  child: AppIconButton.filledTonal(
                    tooltip: l10n.homeMixSaveAsPlaylist,
                    style: ButtonStyle(
                      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                      backgroundColor: WidgetStatePropertyAll(
                        colors.secondaryContainer,
                      ),
                      foregroundColor: WidgetStatePropertyAll(
                        colors.onSecondaryContainer,
                      ),
                    ),
                    onPressed: songs.ready
                        ? () => songs.save(
                            context,
                            '${l10n.listeningStatsTopTracks} · $_period',
                          )
                        : waiting,
                    icon: const AppIcon(Icons.playlist_add, size: 20),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: DeskSongs.heightOf(context, form, rows),
          ),
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: DeskSongs(
              songs: songs,
              shown: shown,
              stretch: _stretch,
              words: widget.words,
              form: form,
            ),
          ),
        ),
        if (whole.tracks.length > DeskLists.shortList)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Visibility(
                visible: long.length > DeskLists.shortList,
                maintainSize: true,
                maintainState: true,
                maintainAnimation: true,
                child: TextButton(
                  onPressed: () => setState(() => _all = !_all),
                  child: Text(
                    _all ? l10n.listeningStatsShowLess : l10n.searchShowAll,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A heading with the first of its [totals] that fits beside it, or none.
class _HeadingTotals extends StatelessWidget {
  const _HeadingTotals({
    required this.title,
    required this.heading,
    required this.totals,
  });

  final InlineSpan title;
  final Widget heading;
  final List<String> totals;

  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium!.copyWith(
      letterSpacing: 0,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(InlineSpan text) {
      final painter = TextPainter(
        text: text,
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxWidth - widthOf(title) - _gap - 1;
        final shown = totals
            .where(
              (text) => widthOf(TextSpan(text: text, style: style)) <= room,
            )
            .firstOrNull;
        return Row(
          children: [
            Flexible(child: heading),
            if (shown != null) ...[
              const SizedBox(width: _gap),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(shown, maxLines: 1, style: style),
              ),
            ],
          ],
        );
      },
    );
  }
}
