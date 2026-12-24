import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/animation_utils.dart'
    show ShimmerLoading, SkeletonBox;
import 'package:mornye/widgets/settings_group.dart';

/// [rows] rows of a settings group while a Link list loads, each as tall as
/// a loaded row with a note: the icon, the title and the note line.
class LinkRowsSkeleton extends StatelessWidget {
  const LinkRowsSkeleton({super.key, this.rows = 3});

  final int rows;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    // The note's style, as SettingsItem sets it.
    final note = materialPhoneLayout(context)
        ? text.bodySmall
        : text.bodyMedium;
    Widget line(TextStyle? style, double width, double height) => Row(
      children: [
        // An empty line sets the loaded line's height.
        Text('', style: style),
        Flexible(
          child: SkeletonBox(width: width, height: height, borderRadius: 4),
        ),
      ],
    );
    return SettingsGroup(
      children: [
        for (var i = 0; i < rows; i++)
          ShimmerLoading(
            surface: settingsGroupColor(context),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tokens.rowPaddingH,
                vertical: tokens.rowPaddingV,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: tokens.rowMinHeight),
                child: Row(
                  children: [
                    const SkeletonBox(width: 24, height: 24, borderRadius: 6),
                    SizedBox(width: tokens.rowIconGap),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          line(text.bodyLarge, 96.0 + i % 3 * 32, 14),
                          const SizedBox(height: 2),
                          line(note, 140.0 - i % 3 * 16, 10),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
