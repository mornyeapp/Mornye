import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/swipe_glyph.dart';
import 'package:mornye/widgets/swipe_removal.dart';
import 'package:mornye/widgets/track_card.dart';

/// End-to-start swipe that removes a track row over a delete background.
///
/// The background takes the row's [TrackCardSegment] corners. With expressive
/// motion the icon grows with the swipe and the fill deepens to the error
/// color once letting go would dismiss. Mornye and reduced motion keep the
/// static background.
class SwipeDeleteDismissible extends StatelessWidget {
  const SwipeDeleteDismissible({
    super.key,
    required this.dismissKey,
    required this.onDismissed,
    required this.child,
    this.confirmDismiss,
  });

  final Key dismissKey;
  final DismissDirectionCallback onDismissed;
  final ConfirmDismissCallback? confirmDismiss;
  final Widget child;

  static const _threshold = 0.4;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final expressive = materialExpressiveEnabled(context);
    final radius =
        TrackCardSegment.radiusOf(context) ?? BorderRadius.circular(12);
    final margin =
        TrackCardSegment.marginOf(context) ??
        const EdgeInsets.symmetric(horizontal: 16, vertical: 4);
    // The fill turns at the threshold on the fast effects spring; reduced
    // motion keeps the short dissolve.
    final tint = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.linear),
    );
    Widget background(Animation<double> progress, bool armed) {
      final reached = expressive && armed;
      return AnimatedContainer(
        duration: tint.duration,
        curve: tint.curve,
        margin: margin,
        decoration: BoxDecoration(
          color: reached ? colorScheme.error : colorScheme.errorContainer,
          borderRadius: radius,
        ),
        // The row slides toward the start, uncovering its end.
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 20),
        child: SwipeGlyph(
          scale: expressive
              ? SwipeGlyph.growth(progress, _threshold)
              : kAlwaysCompleteAnimation,
          armed: reached,
          child: AppIcon(
            Icons.delete_outline,
            color: reached ? colorScheme.onError : colorScheme.onErrorContainer,
          ),
        ),
      );
    }

    return SwipeRemoval(
      key: dismissKey,
      threshold: _threshold,
      confirmDismiss: confirmDismiss,
      onDismissed: onDismissed,
      background: background,
      child: child,
    );
  }
}
