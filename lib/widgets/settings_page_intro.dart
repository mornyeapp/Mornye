import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The top of a Settings page on a phone: a small drawn badge and one
/// sentence that says what the page is for. The badge is decoration, so
/// screen readers hear only the sentence.
class SettingsPageIntro extends StatelessWidget {
  const SettingsPageIntro({
    super.key,
    required this.icon,
    required this.text,
    this.shape = AppShapes.badge,
  });

  final IconData icon;
  final String text;

  /// The expressive shape behind [icon].
  final M3EShapeKind shape;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = settingsHorizontalInset(context, constraints.maxWidth);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            inset + tokens.gapXs,
            tokens.gapXs,
            inset,
            tokens.gapMd,
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: AppShapeBadge(
                  kind: shape,
                  size: 56,
                  color: colorScheme.secondaryContainer,
                  child: AppIcon.adaptive(
                    icon,
                    size: 26,
                    color: colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
              SizedBox(width: tokens.gapLg),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
