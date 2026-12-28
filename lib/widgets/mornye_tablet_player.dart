import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/mornye_playback_button.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_playback_controls.dart';

/// What a Mornye tablet's player holds: the whole transport at its start,
/// the song in the middle, and its menu, the lyrics and Up Next at its end.
/// The mini player draws the glass around it and opens on a tap.
class MornyeTabletPlayer extends ConsumerWidget {
  const MornyeTabletPlayer({
    super.key,
    required this.cover,
    required this.titles,
    required this.onMore,
    required this.onOpenPage,
  });

  static const double height = 64;
  static const double coverSide = 46;

  /// Narrower than this, shuffle and repeat stay on the full player.
  static const double _modesFrom = 560;

  /// The capsule's width over a page [pageWidth] wide: three quarters of it,
  /// as far as the title keeps its room and the glass stays one glance wide.
  static double widthFor(double pageWidth) =>
      math.min(pageWidth, (pageWidth * 0.74).clamp(640.0, 780.0));

  final Widget cover;
  final Widget titles;

  /// Opens the song's menu from its button's context.
  final ValueChanged<BuildContext> onMore;

  /// Opens the full player on its lyrics (1) or Up Next (2).
  final ValueChanged<int> onOpenPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final controller = ref.read(musicPlayerControllerProvider);
    final playing = ref.watch(playbackPlayingProvider);
    final loading = ref.watch(playbackLoadingProvider);
    final kind = ref.watch(playerMediaKindProvider);
    // Talk skips by seconds on both sides of play.
    final skip = kind.isSpoken ? watchSkipSeconds(ref) : null;
    final quiet = scheme.onSurface.withValues(alpha: 0.85);

    Widget step({required bool next}) => MornyePlaybackButton(
      icon: skip == null
          ? (next ? CupertinoIcons.forward_fill : CupertinoIcons.backward_fill)
          : SkipSecondsIcon.cupertinoGlyph(
              next ? skip.forward : skip.back,
              forward: next,
            ),
      tooltip: skip != null
          ? (next
                ? l10n.playerSkipForward(skip.forward)
                : l10n.playerSkipBack(skip.back))
          : next
          ? playerNextTooltip(l10n, kind)
          : playerPreviousTooltip(l10n, kind),
      color: scheme.onSurface,
      iconSize: 27,
      padding: const EdgeInsets.all(9),
      onPressed: skip != null
          ? (next ? controller.skipForward : controller.skipBack)
          : (next ? controller.next : controller.previous),
    );

    Widget page(int page, IconData icon, String label, String name) =>
        AppIconButton(
          key: ValueKey('mornye-tablet-player-$name'),
          tooltip: label,
          iconSize: 23,
          color: quiet,
          icon: AppIcon(icon),
          onPressed: () => onOpenPage(page),
        );

    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final modes = kind.isSong && constraints.maxWidth >= _modesFrom;
          Widget mode(PlayerPlaybackMode mode) => PlayerPlaybackModeButton(
            mode: mode,
            colorScheme: scheme,
            mornyeIconSize: 18,
            dimWhenOff: true,
          );
          return Row(
            children: [
              SizedBox(width: modes ? 14 : 18),
              // Media controls keep their order in right-to-left layouts.
              Row(
                textDirection: TextDirection.ltr,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (modes) mode(PlayerPlaybackMode.shuffle),
                  if (!kind.isLive) step(next: false),
                  MornyePlaybackButton(
                    icon: playing
                        ? CupertinoIcons.pause_fill
                        : CupertinoIcons.play_fill,
                    tooltip: playing ? l10n.actionPause : l10n.tooltipPlay,
                    color: scheme.onSurface,
                    iconSize: 34,
                    padding: const EdgeInsets.all(7),
                    loading: loading,
                    onPressed: loading
                        ? null
                        : () => controller.togglePlayPause(playing),
                  ),
                  if (!kind.isLive) step(next: true),
                  if (modes) mode(PlayerPlaybackMode.repeat),
                ],
              ),
              const SizedBox(width: 18),
              cover,
              const SizedBox(width: 10),
              Expanded(child: titles),
              const SizedBox(width: 8),
              Builder(
                builder: (button) => AppIconButton(
                  key: const ValueKey('mornye-tablet-player-more'),
                  tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                  iconSize: 23,
                  color: quiet,
                  icon: const AppIcon(CupertinoIcons.ellipsis),
                  onPressed: () => onMore(button),
                ),
              ),
              if (!kind.isLive)
                page(
                  1,
                  CupertinoIcons.quote_bubble,
                  kind.isSpoken
                      ? l10n.nowPlayingTranscript
                      : l10n.nowPlayingTabLyrics,
                  'lyrics',
                ),
              page(
                2,
                CupertinoIcons.list_bullet,
                l10n.nowPlayingUpNext,
                'up-next',
              ),
              const SizedBox(width: 16),
            ],
          );
        },
      ),
    );
  }
}
