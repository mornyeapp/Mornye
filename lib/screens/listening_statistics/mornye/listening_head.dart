import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_shares.dart';
import 'package:mornye/screens/listening_statistics/mornye/rolling_figure.dart';
import 'package:mornye/screens/listening_statistics/mornye/round_button.dart';
import 'package:mornye/screens/listening_statistics/mornye/share_dot.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';

/// The name of a share: its artist, or everyone else.
String shareName(ListeningWords words, ListeningShares shares, int share) =>
    share == othersShare
    ? words.l10n.listeningStatsOthers
    : shares.names[share]!;

/// What the chart says at this moment: whose time and when, how long, and
/// one line more. The arrows lead to the window before and after.
class ListeningHead extends StatelessWidget {
  const ListeningHead({
    super.key,
    required this.shares,
    required this.choice,
    required this.look,
    required this.words,
    required this.onEarlier,
    required this.onLater,
  });

  final ListeningShares shares;
  final ListeningChoice choice;
  final ListeningLook look;
  final ListeningWords words;
  final VoidCallback? onEarlier;
  final VoidCallback? onLater;

  static EdgeInsets padding(ListeningLook look) => switch (look.form) {
    ListeningForm.phone => const EdgeInsets.only(top: 22, bottom: 16),
    ListeningForm.tablet => const EdgeInsets.only(top: 14, bottom: 20),
    ListeningForm.desk => const EdgeInsets.only(top: 16, bottom: 18),
  };

  static TextStyle body(BuildContext context, ListeningLook look) =>
      Theme.of(context).textTheme.bodySmall!.copyWith(
        fontSize: look.bodySize,
        height: look.phone ? 19 / 15 : 20 / look.bodySize,
        letterSpacing: look.desk ? 0 : -.2,
      );

  @override
  Widget build(BuildContext context) {
    final l10n = words.l10n;
    final gray = body(context, look);
    return Padding(
      padding: padding(look),
      child: ListenableBuilder(
        listenable: choice.both,
        builder: (context, buttons) {
          final window = shares.spans.chart.window;
          final share = switch (choice.share.value) {
            final share? when shares.isHeard(share) => share,
            _ => null,
          };
          final bar = switch (choice.bar.value) {
            final bar? when bar < window.bars => bar,
            _ => null,
          };
          final when = bar == null
              ? words.window(window)
              : words.bar(window, bar);
          final whole = bar == null && share == null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          share == null
                              ? when
                              : '${shareName(words, shares, share)} · $when',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: gray.copyWith(fontWeight: FontWeight.w500),
                        ),
                        // Digits roll without painting the page.
                        RepaintBoundary(
                          child: RollingFigure(
                            text: words.time(
                              shares.time(bar: bar, share: share),
                            ),
                            size: look.figureSize,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  buttons!,
                ],
              ),
              Stack(
                children: [
                  // Keeps its room, or the bars would move under a finger
                  // that picks one.
                  Visibility.maintain(
                    visible: whole,
                    child: ExcludeSemantics(
                      excluding: !whole,
                      child: _comparison(context, gray),
                    ),
                  ),
                  if (!whole)
                    Text(
                      _mostly(shares.songs(bar: bar, share: share), share),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: gray,
                    ),
                ],
              ),
            ],
          );
        },
        child: RoundButtons(
          drop: 5,
          children: [
            RoundButton(
              icon: Icons.chevron_left,
              label: l10n.listeningStatsEarlier,
              size: look.buttonSize,
              onPressed: onEarlier,
            ),
            RoundButton(
              icon: Icons.chevron_right,
              label: l10n.listeningStatsLater,
              size: look.buttonSize,
              onPressed: onLater,
            ),
          ],
        ),
      ),
    );
  }

  String _mostly(List<ListeningTotal> songs, int? share) {
    if (songs.isEmpty) return words.l10n.listeningStatsNoMusic;
    final song = songs.first.track;
    // An artist who is named above needs no second mention.
    return share == null || share == othersShare
        ? words.mostly(song)
        : words.l10n.listeningStatsMostlySong(song.title);
  }

  /// How the window compares, led by the difference.
  Widget _comparison(BuildContext context, TextStyle style) {
    final chart = shares.spans.chart;
    final text = words.details(chart);
    final change = chart.summary.milliseconds - (chart.beforeMilliseconds ?? 0);
    final time = words.time(change.abs());
    final at = words.comparison(chart) == null ? -1 : text.indexOf(time);
    if (at < 0) return Text(text, style: style);
    final ink = Theme.of(context).colorScheme.onSurface;
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 2),
              child: AppIcon.adaptive(
                change > 0 ? Icons.arrow_upward : Icons.arrow_downward,
                size: look.bodySize,
                color: ink,
              ),
            ),
          ),
          TextSpan(text: text.substring(0, at)),
          TextSpan(
            text: time,
            style: style.copyWith(color: ink, fontWeight: FontWeight.w600),
          ),
          TextSpan(text: text.substring(at + time.length)),
        ],
      ),
      semanticsLabel: text,
      style: style,
    );
  }
}

/// Who the colors are, with their time of what is chosen. A tap leaves only
/// that share in the bars, and another one brings the rest back.
class ListeningLegend extends StatelessWidget {
  const ListeningLegend({
    super.key,
    required this.shares,
    required this.choice,
    required this.look,
    required this.words,
  });

  final ListeningShares shares;
  final ListeningChoice choice;
  final ListeningLook look;
  final ListeningWords words;

  /// How far an entry reaches past its words, which stand on the page's edge.
  static const double bleed = 10;

  static double entryHeight(BuildContext context, ListeningLook look) {
    final scaler = MediaQuery.textScalerOf(context);
    double line(double size) => (scaler.scale(size) * 1.25).ceilToDouble();
    return look.desk ? line(13) + line(12) + 15 : line(15) + line(14) + 17;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: choice.both,
    builder: (context, _) {
      final bar = switch (choice.bar.value) {
        final bar? when bar < shares.bars.length => bar,
        _ => null,
      };
      final times = shares.of(bar);
      final entries = [
        for (var share = 0; share < shareCount; share++)
          if (shares.isHeard(share))
            _LegendEntry(
              key: ValueKey(share),
              share: share,
              name: shareName(words, shares, share),
              time: times[share] == 0
                  ? words.l10n.listeningStatsNoMusic
                  : words.time(times[share]),
              chosen: choice.share.value == share,
              quiet: choice.share.value != null && choice.share.value != share,
              look: look,
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                choice.share.value = choice.share.value == share ? null : share;
              },
            ),
      ];
      final across = look.legendColumns(context);
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          children: [
            for (var from = 0; from < entries.length; from += across)
              Padding(
                padding: EdgeInsets.only(top: from == 0 ? 0 : 2),
                child: Row(
                  spacing: across == 4 ? 2 : 6,
                  children: [
                    for (var i = from; i < from + across; i++)
                      Expanded(
                        // Others is short and leaves room for a name.
                        flex: across == 4 && i == othersShare ? 3 : 4,
                        child: i < entries.length
                            ? entries[i]
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _LegendEntry extends StatelessWidget {
  const _LegendEntry({
    super.key,
    required this.share,
    required this.name,
    required this.time,
    required this.chosen,
    required this.quiet,
    required this.look,
    required this.onTap,
  });

  final int share;
  final String name;
  final String time;
  final bool chosen;
  final bool quiet;
  final ListeningLook look;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final desk = look.desk;
    final fade = MornyeMotion.effects;
    final radius = BorderRadius.circular(desk ? 10 : 14);
    final nameStyle = ListeningHead.body(context, look).copyWith(
      fontSize: desk ? 13 : 15,
      color: colors.onSurface,
      fontWeight: FontWeight.w600,
      height: 1.25,
    );
    final timeStyle = nameStyle.copyWith(
      fontSize: desk ? 12 : 14,
      color: colors.onSurfaceVariant,
      fontWeight: FontWeight.w400,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: chosen,
        child: AnimatedOpacity(
          duration: fade.duration,
          curve: fade.curve,
          opacity: quiet ? .45 : 1,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: chosen ? 1 : 0),
            duration: fade.duration,
            curve: fade.curve,
            builder: (context, shown, child) => Material(
              color: controlFill(context).withValues(alpha: shown.clamp(0, 1)),
              borderRadius: radius,
              child: child,
            ),
            child: InkWell(
              onTap: onTap,
              borderRadius: radius,
              hoverColor: colors.onSurface.withValues(alpha: .06),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: ListeningLegend.bleed,
                  vertical: desk ? 7 : 8,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height:
                          MediaQuery.textScalerOf(
                            context,
                          ).scale(nameStyle.fontSize!) *
                          nameStyle.height!,
                      child: Center(child: ShareDot(share: share)),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: nameStyle,
                          ),
                          const SizedBox(height: 1),
                          Text(
                            time,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: timeStyle,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
