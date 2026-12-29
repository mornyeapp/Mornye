import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/preview_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/preview_button.dart' show SongPreview;

/// Says on a picture that a press lets the song be heard. A ring runs around
/// it as far as the preview has come.
class FeedPreviewMark extends StatelessWidget {
  const FeedPreviewMark({
    super.key,
    required this.preview,
    required this.side,
    required this.color,
    required this.ink,
  });

  final SongPreview preview;
  final double side;
  final Color color;
  final Color ink;

  static bool _sounds(SongPreview preview) => switch (preview.status) {
    PreviewStatus.playing || PreviewStatus.loading => true,
    PreviewStatus.paused || PreviewStatus.idle => false,
  };

  /// What a press on the song does, for people who hear it.
  static String hint(BuildContext context, SongPreview preview) =>
      _sounds(preview) ? context.l10n.previewStop : context.l10n.previewPlay;

  @override
  Widget build(BuildContext context) {
    final status = preview.status;
    final sounds = _sounds(preview);
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    // Merges into the row it lies in.
    return Semantics(
      onTapHint: hint(context, preview),
      child: AnimatedContainer(
        duration: motion.duration,
        curve: motion.curve,
        width: side,
        height: side,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: ExcludeSemantics(
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (status != PreviewStatus.idle && !preview.ofPlayer)
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.all(side * 0.05),
                    child: _Ring(
                      waits: status == PreviewStatus.loading,
                      width: side * 0.075,
                      ink: ink,
                    ),
                  ),
                ),
              GlyphSwap(
                value: sounds,
                child: AppIcon(
                  sounds ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: side * 0.56,
                  color: ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The mark on the small cover of a row: in its corner at rest, and in the
/// middle of a darker cover while the song is heard.
class FeedCoverPreview extends StatelessWidget {
  const FeedCoverPreview({
    super.key,
    required this.preview,
    required this.heard,
    required this.side,
  });

  final SongPreview preview;
  final bool heard;

  /// Of the cover.
  final double side;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return AnimatedContainer(
      duration: motion.duration,
      curve: Curves.easeOutCubic,
      width: side,
      height: side,
      padding: EdgeInsets.all(heard ? 6 : 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: heard ? 0.5 : 0),
        borderRadius: BorderRadius.circular(12),
      ),
      child: AnimatedAlign(
        duration: motion.duration,
        curve: motion.curve,
        alignment: heard ? Alignment.center : AlignmentDirectional.bottomEnd,
        child: FeedPreviewMark(
          preview: preview,
          side: heard ? side - 12 : 22,
          color: Colors.black.withValues(alpha: heard ? 0 : 0.58),
          ink: Colors.white,
        ),
      ),
    );
  }
}

class _Ring extends ConsumerWidget {
  const _Ring({required this.waits, required this.width, required this.ink});

  final bool waits;
  final double width;
  final Color ink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // In steps a ring this small can show.
    final heard = waits
        ? null
        : ref.watch(
            previewPlayerProvider.select((s) {
              final whole = s.duration.inMilliseconds;
              if (whole <= 0) return 0.0;
              final part = s.position.inMilliseconds / whole;
              return (part.clamp(0.0, 1.0) * 120).round() / 120;
            }),
          );
    if (heard == null) return _circle(null);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: heard),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      builder: (context, value, _) => _circle(value),
    );
  }

  Widget _circle(double? value) => CircularProgressIndicator(
    value: value,
    strokeWidth: width,
    strokeCap: StrokeCap.round,
    color: ink,
    backgroundColor: ink.withValues(alpha: 0.22),
  );
}
