import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The top of a Settings page on a phone: the shared round badge and one
/// sentence that says what the page is for. The badge is decoration, so
/// screen readers hear only the sentence.
class SettingsPageIntro extends StatelessWidget {
  const SettingsPageIntro({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
              StateBadge(icon: icon),
              SizedBox(width: tokens.gapLg),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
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
