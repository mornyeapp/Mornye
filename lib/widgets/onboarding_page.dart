import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart';

// The pieces first-run setup and the tutorial share on a Material phone:
// the page title of the tabs, connected row boxes and one filled action.

/// A tab's expanded page title on a Material phone: 34/40, bold and tight.
TextStyle? onboardingTitleStyle(BuildContext context) =>
    Theme.of(context).textTheme.displaySmall?.copyWith(
      fontSize: 34,
      height: 40 / 34,
      letterSpacing: -0.8,
      fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.onSurface,
    );

/// The back button of a Material page header: a tonal circle.
class OnboardingBackButton extends StatelessWidget {
  const OnboardingBackButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AppIconButton.filledTonal(
      onPressed: onPressed,
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      icon: const AppIcon(Icons.arrow_back),
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(
          colorScheme.surfaceContainerHighest,
        ),
        foregroundColor: WidgetStatePropertyAll(colorScheme.onSurface),
      ),
    );
  }
}

/// A page's opening on the start edge: a round badge, the large title and
/// one short line. While [active] is false the badge waits higher up and the
/// text is clear, so a page that turns in settles into place.
class OnboardingHeading extends StatelessWidget {
  const OnboardingHeading({
    super.key,
    required this.title,
    required this.description,
    this.icon,
    this.badge,
    this.active = true,
  });

  final String title;
  final String description;

  /// The glyph in the round badge; [badge] replaces the whole badge.
  final IconData? icon;
  final Widget? badge;
  final bool active;

  static const badgeSize = 56.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final drop = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 300), Curves.easeOut),
    );
    final mark =
        badge ??
        Container(
          width: badgeSize,
          height: badgeSize,
          decoration: BoxDecoration(
            color: colorScheme.secondaryContainer,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: AppIcon(
              icon ?? Icons.circle,
              size: 28,
              color: colorScheme.onSecondaryContainer,
            ),
          ),
        );
    Widget fading(Widget child) => AnimatedOpacity(
      duration: fade.duration,
      curve: fade.curve,
      opacity: active ? 1 : 0,
      child: child,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: AnimatedContainer(
            duration: drop.duration,
            curve: drop.curve,
            transform: Matrix4.translationValues(0, active ? 0 : -16, 0),
            child: mark,
          ),
        ),
        SizedBox(height: context.tokens.gapXl),
        fading(
          Semantics(
            header: true,
            child: Text(title, style: onboardingTitleStyle(context)),
          ),
        ),
        SizedBox(height: context.tokens.gapMd),
        fading(
          Text(
            description,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }
}

/// One row box of a connected run: the group fill of the Settings pages,
/// card corners at the ends of the run and tight corners between rows.
/// A [selected] row takes the selected fill on the effects spring.
class OnboardingRowBox extends StatelessWidget {
  const OnboardingRowBox({
    super.key,
    required this.first,
    required this.last,
    required this.child,
    this.selected = false,
    this.onTap,
  });

  final bool first;
  final bool last;
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fill = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    final row = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.tokens.rowPaddingH,
        vertical: context.tokens.rowPaddingV,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: context.tokens.rowMinHeight),
        child: Align(alignment: AlignmentDirectional.centerStart, child: child),
      ),
    );
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(
        end: selected
            ? colorScheme.secondaryContainer
            : settingsGroupColor(context),
      ),
      duration: fill.duration,
      curve: fill.curve,
      builder: (context, color, child) => Material(
        color: color,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: connectedRowRadius(context, first: first, last: last),
        ),
        child: child,
      ),
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
  }
}

/// A connected run of [rows], 2dp apart. With [stagger] the rows rise in
/// one after another, as the app's lists reveal.
class OnboardingRows extends StatelessWidget {
  const OnboardingRows({super.key, required this.rows, this.stagger = false});

  final List<Widget> rows;
  final bool stagger;

  @override
  Widget build(BuildContext context) {
    final last = rows.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const SizedBox(height: 2),
          _maybeStagger(
            index,
            OnboardingRowBox(
              first: index == 0,
              last: index == last,
              child: row,
            ),
          ),
        ],
      ],
    );
  }

  Widget _maybeStagger(int index, Widget child) => stagger
      ? StaggeredListItem(
          index: index,
          staggerDelay: const Duration(milliseconds: 100),
          child: child,
        )
      : child;
}

/// A row's content: a quiet glyph and its text, as a Settings row.
class OnboardingRowContent extends StatelessWidget {
  const OnboardingRowContent({
    super.key,
    required this.icon,
    required this.text,
    this.iconColor,
    this.emphasis = false,
    this.trailing,
  });

  final IconData icon;
  final String text;
  final Color? iconColor;

  /// A status line in the stronger weight.
  final bool emphasis;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Row(
      children: [
        AppIcon.adaptive(
          icon,
          size: 24,
          color: iconColor ?? colorScheme.onSurfaceVariant,
        ),
        SizedBox(width: context.tokens.rowIconGap),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: emphasis ? FontWeight.w600 : null,
            ),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

/// The fixed footer: the page's one filled action across the width, and an
/// optional quiet text action under it.
class OnboardingActionBar extends StatelessWidget {
  const OnboardingActionBar({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final secondary = secondaryLabel;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.gapLg,
        tokens.gapSm,
        tokens.gapLg,
        tokens.gapLg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExpressiveButton(
            onPressed: onPressed,
            icon: loading
                ? AppLoadingIndicator(
                    size: 20,
                    color: theme.colorScheme.onPrimary,
                  )
                : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              textStyle: theme.textTheme.titleMedium,
            ),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (secondary != null) ...[
            SizedBox(height: tokens.gapXs),
            ExpressiveButton(
              text: true,
              onPressed: onSecondary,
              style: TextButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                foregroundColor: theme.colorScheme.onSurfaceVariant,
              ),
              child: Text(secondary),
            ),
          ],
        ],
      ),
    );
  }
}
