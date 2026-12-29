import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_statistics/listening_bars.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

/// The listening statistics before the first song: soft bars, and a way to
/// play one, or to record again where that is off.
class ListeningNothing extends ConsumerStatefulWidget {
  const ListeningNothing({
    super.key,
    required this.today,
    required this.recording,
    required this.plotHeight,
    required this.onLook,
    this.maxWidth = double.infinity,
    this.maxBarWidth = 72,
    this.edge = 24,
  });

  final DateTime today;
  final bool recording;
  final double plotHeight;

  /// Reads the record again, while the first song is on its way into it.
  final VoidCallback onLook;

  /// The widest the bars stand.
  final double maxWidth;

  /// As in [ListeningGhostBars].
  final double maxBarWidth;
  final double edge;

  @override
  ConsumerState<ListeningNothing> createState() => _ListeningNothingState();
}

class _ListeningNothingState extends ConsumerState<ListeningNothing> {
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
    final theme = Theme.of(context);
    final recording = widget.recording;
    final hasSongs = ref.watch(
      localLibraryProvider.select((s) => s.totalCount > 0),
    );
    return Column(
      children: [
        const SizedBox(height: 24),
        Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.maxWidth),
            child: ListeningGhostBars(
              today: widget.today,
              plotHeight: widget.plotHeight,
              maxBarWidth: widget.maxBarWidth,
              edge: widget.edge,
            ),
          ),
        ),
        const SizedBox(height: 28),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.edge),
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
