import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_chart_view.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_head.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_lists.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_shares.dart'
    show shareCount;
import 'package:mornye/screens/listening_statistics/mornye/rolling_figure.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The head, the bars and the legend before they are read, at their places.
class ListeningChartSkeleton extends StatelessWidget {
  const ListeningChartSkeleton({
    super.key,
    required this.look,
    required this.window,
  });

  final ListeningLook look;
  final ListeningWindow window;

  /// Uneven, as days are.
  static const _heights = [.46, .7, .38, .62, .84, .55, .3];

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final body = ListeningHead.body(context, look);
    final line = scaler.scale(body.fontSize!) * body.height!;
    final width = look.barWidth(window.span);
    final across = look.legendColumns(context);
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: ListeningHead.padding(look),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Line(height: line, width: 110),
                _Line(
                  height: RollingFigure.heightOf(context, look.figureSize),
                  width: look.figureSize * 4.2,
                ),
                _Line(height: line, width: 210),
              ],
            ),
          ),
          SizedBox(
            height: look.plot + ListeningChartView.wordsHeight(context),
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                end: look.axisRoom,
                bottom: ListeningChartView.wordsHeight(context),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var bar = 0; bar < window.bars; bar++)
                    Expanded(
                      child: Center(
                        heightFactor: 1,
                        child: SkeletonBox(
                          width: width,
                          height: look.plot * _heights[bar % _heights.length],
                          borderRadius: 5,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                for (var i = 0; i < across; i++)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        for (var row = 0; row < shareCount ~/ across; row++)
                          _Line(
                            height: ListeningLegend.entryHeight(context, look),
                            width: 96,
                            thickness: 14,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The songs before they are read.
class ListeningSongsSkeleton extends StatelessWidget {
  const ListeningSongsSkeleton({super.key, required this.look});

  final ListeningLook look;

  @override
  Widget build(BuildContext context) {
    final cover = look.desk ? 38.0 : 46.0;
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Line(
            height: ListeningSongs.headingHeight(context, look),
            width: 120,
            thickness: look.headingSize,
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < look.songs; i++)
            SizedBox(
              height: ListeningSongRow.heightOf(context, look),
              child: Row(
                children: [
                  SkeletonBox(
                    width: cover,
                    height: cover,
                    borderRadius: look.desk ? 5 : 7,
                  ),
                  SizedBox(width: look.desk ? 12 : 14),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      SkeletonBox(width: 130 + i % 3 * 24, height: 12),
                      const SkeletonBox(width: 88, height: 10),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.height, required this.width, this.thickness});

  final double height;
  final double width;
  final double? thickness;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: SkeletonBox(
        width: width,
        height: thickness ?? height * .62,
        borderRadius: 6,
      ),
    ),
  );
}

/// The page before the first song: what will be here, and a way to play one
/// or to record again where that is off.
class ListeningEmpty extends ConsumerStatefulWidget {
  const ListeningEmpty({
    super.key,
    required this.recording,
    required this.onLook,
  });

  final bool recording;

  /// Reads the record again, while the first song is on its way into it.
  final VoidCallback onLook;

  @override
  ConsumerState<ListeningEmpty> createState() => _ListeningEmptyState();
}

class _ListeningEmptyState extends ConsumerState<ListeningEmpty> {
  Timer? _firstSong;

  @override
  void dispose() {
    _firstSong?.cancel();
    super.dispose();
  }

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
      if (timer.tick > 15) return timer.cancel();
      widget.onLook();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final recording = widget.recording;
    final hasSongs = ref.watch(
      localLibraryProvider.select((s) => s.totalCount > 0),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: MornyePlainActionScope(
        child: EmptyState(
          icon: Icons.bar_chart,
          title: recording
              ? l10n.listeningStatsEmptyTitle
              : l10n.listeningStatsRecordingOffTitle,
          message: recording
              ? l10n.listeningStatsFirstBar
              : l10n.listeningStatsTurnOnHint,
          action: !recording || hasSongs
              ? ExpressiveButton(
                  onPressed: recording
                      ? _shuffle
                      : () => ref
                            .read(settingsProvider.notifier)
                            .setListeningStatisticsEnabled(true),
                  child: Text(
                    recording
                        ? l10n.nowPlayingShuffleLibrary
                        : l10n.listeningStatsTurnOn,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

/// The recording switch and Clear, at the end of the page, and what is kept.
class ListeningFoot extends ConsumerWidget {
  const ListeningFoot({
    super.key,
    required this.look,
    required this.canClear,
    required this.clearing,
    required this.onClear,
  });

  final ListeningLook look;

  /// False while there is nothing to clear, and the switch stands alone.
  final bool canClear;
  final bool clearing;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final group = SettingsGroup(
      margin: EdgeInsets.zero,
      children: [
        SettingsSwitchItem(
          title: l10n.listeningStatsRecord,
          value: ref.watch(
            settingsProvider.select((s) => s.listeningStatisticsEnabled),
          ),
          enabled: !clearing,
          onChanged: (value) => ref
              .read(settingsProvider.notifier)
              .setListeningStatisticsEnabled(value),
          showDivider: canClear,
        ),
        if (canClear)
          SettingsItem(
            title: l10n.listeningStatsClear,
            titleColor: theme.colorScheme.error,
            showChevron: false,
            showDivider: false,
            onTap: clearing ? null : onClear,
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (look.desk) MornyeSettingsTheme(child: group) else group,
        Padding(
          padding: EdgeInsets.fromLTRB(
            look.desk ? 14 : 18,
            9,
            look.desk ? 14 : 18,
            0,
          ),
          child: Text(
            l10n.listeningStatsRecordShort,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: look.desk ? 12 : 13,
              height: 1.38,
              letterSpacing: 0,
            ),
          ),
        ),
      ],
    );
  }
}
