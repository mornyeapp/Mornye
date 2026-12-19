import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

/// The icon of a Settings category on a phone: a glyph on a soft tonal
/// disc, the same quiet fill for every category.
class SettingsCategoryBadge extends StatelessWidget {
  const SettingsCategoryBadge({super.key, required this.icon, this.size = 40});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colorScheme.secondaryContainer,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: AppIcon.adaptive(
          icon,
          size: size * 0.55,
          color: colorScheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

/// A row that opens a Settings page on a phone: the category badge, the
/// title and one plain line about what is inside.
class SettingsCategoryRow extends StatelessWidget {
  const SettingsCategoryRow({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.titleTrailing,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? description;
  final Widget? titleTrailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final description = this.description;
    final row = InkWell(
      onTap: onTap,
      splashColor: colorScheme.primary.withValues(alpha: 0.12),
      highlightColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.gapLg,
            tokens.gapMd,
            tokens.gapMd,
            tokens.gapMd,
          ),
          child: Row(
            children: [
              SettingsCategoryBadge(icon: icon),
              SizedBox(width: tokens.gapLg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(title, style: theme.textTheme.bodyLarge),
                        ),
                        if (titleTrailing case final trailing?) ...[
                          SizedBox(width: tokens.gapSm),
                          trailing,
                        ],
                      ],
                    ),
                    if (description != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(width: tokens.gapSm),
              AppIcon(
                Icons.chevron_right,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
    // A search result can land on a category row of a page that lists them.
    if (settingsSearchTargetOf(context) == null) return row;
    return SettingsSearchTarget(label: title, child: row);
  }
}
