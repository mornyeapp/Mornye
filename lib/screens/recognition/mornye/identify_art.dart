import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/screens/recognition/mornye/identify_bars.dart';
import 'package:mornye/screens/recognition/mornye/identify_form.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// The place of the cover. It listens until the cover is known.
class IdentifyArt extends StatefulWidget {
  const IdentifyArt({
    super.key,
    required this.form,
    required this.phase,
    required this.cover,
  });

  final IdentifyForm form;
  final RecognitionPhase phase;

  /// The cover of the song on show, null while there is none.
  final String? cover;

  @override
  State<IdentifyArt> createState() => _IdentifyArtState();
}

class _IdentifyArtState extends State<IdentifyArt> {
  /// The cover that could not be loaded.
  String? _missing;

  @override
  Widget build(BuildContext context) {
    final IdentifyForm(:art, :corner, :bars, :note, :isSheet) = widget.form;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final corners = BorderRadius.circular(corner);
    final fade = MornyeMotion.effects;
    final cover = widget.cover;
    final image = cover == null || cover == _missing
        ? null
        : coverImageProvider(
            cover,
            cacheWidth: (art * MediaQuery.devicePixelRatioOf(context)).round(),
          );
    // The bars wait in their place until a cover that comes has loaded.
    final (listens, glyph) = switch (widget.phase) {
      RecognitionPhase.listening ||
      RecognitionPhase.processing => (true, Icons.music_note),
      RecognitionPhase.result => (image != null, Icons.music_note),
      RecognitionPhase.permissionDenied => (false, Icons.mic_off),
      _ => (false, Icons.music_note),
    };
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: art,
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: corners,
                // A panel's glass gives the colour, as its buttons do.
                color: isSheet
                    ? theme.brightness == Brightness.dark
                          ? scheme.surfaceContainerHigh
                          : scheme.surfaceContainerHighest
                    : MornyeTheme.controlFill(context),
              ),
            ),
            for (final (shown, child) in [
              (
                listens,
                IdentifyBars(
                  size: bars,
                  color: scheme.onSurfaceVariant,
                  phase: widget.phase,
                ),
              ),
              (
                !listens,
                AppIcon(glyph, size: note, color: scheme.onSurfaceVariant),
              ),
            ])
              AnimatedOpacity(
                opacity: shown ? 1 : 0,
                duration: fade.duration,
                curve: fade.curve,
                child: Center(child: child),
              ),
            AnimatedSwitcher(
              duration: fade.duration,
              switchInCurve: const Threshold(0),
              switchOutCurve: fade.leaving,
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [...previous, ?current],
              ),
              child: image == null
                  ? const SizedBox.shrink()
                  : _Cover(
                      key: ValueKey(cover),
                      image: image,
                      corners: corners,
                      raised: isSheet,
                      onMissing: () {
                        if (mounted) setState(() => _missing = cover);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A cover that grows into its place once it has loaded.
class _Cover extends StatelessWidget {
  const _Cover({
    super.key,
    required this.image,
    required this.corners,
    required this.raised,
    required this.onMissing,
  });

  final ImageProvider image;
  final BorderRadius corners;
  final bool raised;
  final VoidCallback onMissing;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final grow = MornyeMotion.standard;
    final fade = MornyeMotion.effectsFast;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Image(
      image: image,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) => onMissing());
        return const SizedBox.shrink();
      },
      frameBuilder: (context, child, frame, synchronously) {
        final here = frame != null || synchronously ? 1.0 : 0.0;
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: here),
          duration: fade.duration,
          curve: fade.curve,
          builder: (context, shown, child) =>
              Opacity(opacity: shown.clamp(0, 1), child: child),
          child: TweenAnimationBuilder<double>(
            tween: Tween(
              begin: still ? 1 : .9,
              end: still ? 1 : .9 + .1 * here,
            ),
            duration: grow.duration,
            curve: grow.curve,
            builder: (context, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: corners,
                boxShadow: [
                  if (raised)
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? .32 : .18),
                      blurRadius: 26,
                      offset: const Offset(0, 9),
                    ),
                ],
              ),
              child: ClipRRect(borderRadius: corners, child: child),
            ),
          ),
        );
      },
    );
  }
}
