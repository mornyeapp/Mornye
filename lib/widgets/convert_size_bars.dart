import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/song_menu/menu_buttons.dart'
    show MenuChangingText;

/// How large the files are now and about how large they get, with a bar for
/// each that follows the format chosen.
class ConvertSizeBars extends StatelessWidget {
  const ConvertSizeBars({
    super.key,
    required this.now,
    required this.after,
    required this.target,
  });

  final int now;
  final int after;

  /// What they become, such as "MP3 320k".
  final String target;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final largest = math.max(1, math.max(now, after));
    final size = theme.textTheme.titleLarge!;
    final quiet = theme.textTheme.bodySmall!.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    Widget bar(int bytes, Color color) => TweenAnimationBuilder<double>(
      tween: Tween(end: bytes / largest),
      duration: motion.duration,
      curve: motion.curve,
      builder: (_, share, _) => FractionallySizedBox(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: share.clamp(0.02, 1.0),
        child: Container(
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(5),
          ),
        ),
      ),
    );
    return MergeSemantics(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          tokens.gapXl,
          tokens.gapXs,
          tokens.gapXl,
          tokens.gapSm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatBytes(now),
                        style: size,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(l10n.convertSizeNow, style: quiet),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: tokens.gapSm),
                  child: AppIcon(
                    Icons.arrow_forward_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MenuChangingText(
                        l10n.convertSizeAbout(formatBytes(after)),
                        style: size,
                      ),
                      MenuChangingText(target, style: quiet),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: tokens.gapMd),
            bar(now, scheme.outlineVariant),
            const SizedBox(height: 4),
            bar(after, scheme.primary),
          ],
        ),
      ),
    );
  }
}
