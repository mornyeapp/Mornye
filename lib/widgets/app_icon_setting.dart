import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/providers/app_icon_provider.dart';
import 'package:mornye/services/app_icon_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressGive;
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

/// The Appearance group "App icon": the launcher icons and "Match the app
/// color". Hidden where the icon cannot change: computers, TVs, Android 7.
class AppIconSetting extends ConsumerWidget {
  const AppIconSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!AppIconService.platformOffers ||
        ref.watch(appIconSupportedProvider).asData?.value != true) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final settings = ref.watch(appIconProvider);
    final notifier = ref.read(appIconProvider.notifier);
    final mornye = context.isMornye;
    final matchSwitch = SettingsSwitchItem(
      key: const ValueKey('app-icon-match-color'),
      icon: Icons.color_lens_outlined,
      title: l10n.appIconMatchColor,
      subtitle: l10n.appIconMatchColorSubtitle,
      value: settings.matchAppColor,
      onChanged: notifier.setMatchAppColor,
      showDivider: !mornye,
    );
    final choices = Padding(
      padding: mornye
          ? settingsRowPadding(context, const EdgeInsets.all(16))
          : const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppIconChoices(
            icons: AppIconVariant.offered(
              season: ref.watch(holidaySeasonProvider),
            ),
            selected: settings.icon,
            onSelected: (icon) => unawaited(notifier.choose(icon)),
          ),
          for (final note in [
            if (settings.icon == AppIconVariant.holiday)
              l10n.appIconHolidayNote,
            // Android swaps the launcher entry once the person leaves.
            if (defaultTargetPlatform == TargetPlatform.android)
              l10n.appIconLeaveNote,
          ]) ...[
            const SizedBox(height: 12),
            Text(
              note,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(title: l10n.appIconTitle),
        // Each style lays the group out as its own Color group does.
        if (mornye)
          SettingsGroup(children: [choices, matchSwitch])
        else
          SettingsRevealGroup(children: [matchSwitch, choices]),
      ],
    );
  }
}

/// The icon tiles, the chosen one marked. Material sets them in a scrolling
/// row like the color swatches, Mornye in a grid that fits the group.
class AppIconChoices extends StatelessWidget {
  const AppIconChoices({
    super.key,
    required this.icons,
    required this.selected,
    required this.onSelected,
  });

  final List<AppIconVariant> icons;
  final AppIconVariant selected;
  final ValueChanged<AppIconVariant> onSelected;

  static const double _material = 64;
  static const double _gap = 12;

  static String label(BuildContext context, AppIconVariant icon) {
    final l10n = context.l10n;
    return switch (icon) {
      AppIconVariant.brand => l10n.appIconTeal,
      AppIconVariant.green => l10n.appIconGreen,
      AppIconVariant.purple => l10n.appIconPurple,
      AppIconVariant.blue => l10n.appIconBlue,
      AppIconVariant.red => l10n.appIconRed,
      AppIconVariant.orange => l10n.appIconOrange,
      AppIconVariant.pink => l10n.appIconPink,
      AppIconVariant.ink => l10n.appIconBlack,
      AppIconVariant.white => l10n.appIconWhite,
      AppIconVariant.holiday => l10n.appIconHoliday,
    };
  }

  Widget _tile(BuildContext context, AppIconVariant icon, double size) =>
      AppIconTile(
        key: ValueKey('app-icon-${icon.id}'),
        icon: icon,
        size: size,
        selected: icon == selected,
        label: label(context, icon),
        onTap: () => onSelected(icon),
      );

  @override
  Widget build(BuildContext context) {
    if (!context.isMornye) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          children: [
            for (final icon in icons)
              Padding(
                padding: EdgeInsetsDirectional.only(
                  end: icon == icons.last ? 0 : _gap,
                ),
                child: _tile(context, icon, _material),
              ),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // Four to a row, as on a home screen; three when four would fall
        // under a 48 point target. The columns spread across the group.
        final width = constraints.maxWidth;
        var columns = 4;
        if ((width - (columns - 1) * _gap) / columns < 48) columns = 3;
        final size = ((width - (columns - 1) * _gap) / columns).clamp(
          48.0,
          60.0,
        );
        final spacing = columns * size >= width
            ? _gap
            : (width - columns * size) / (columns - 1);
        return Wrap(
          spacing: spacing,
          runSpacing: _gap,
          children: [for (final icon in icons) _tile(context, icon, size)],
        );
      },
    );
  }
}

/// One launcher icon drawn from its color pair and the brand mark; the
/// holiday icon is a picture.
class AppIconTile extends StatelessWidget {
  const AppIconTile({
    super.key,
    required this.icon,
    required this.size,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final AppIconVariant icon;
  final double size;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  static const _mark = 'assets/images/logo-transparent.png';
  static const _holiday = 'assets/images/app_icon_holiday.png';
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    final scheme = Theme.of(context).colorScheme;
    // The mark's height in the launcher's view of the icon: 59 percent on
    // Android, 55 on iOS (the asset adds two percent of padding).
    final markHeight =
        size * (defaultTargetPlatform == TargetPlatform.iOS ? 0.56 : 0.60);
    final scale = MediaQuery.devicePixelRatioOf(context);
    // The 608 by 800 mark is 19:25. Decode one size for all its tints,
    // keeping the intrinsic aspect ratio exact even at fractional scales.
    final markPixels = (markHeight * scale / 25).ceil().clamp(1, 32) * 25;
    final white = icon == AppIconVariant.white;
    // On a light page a hairline keeps the white tile's edge.
    final side = white && scheme.brightness == Brightness.light
        ? BorderSide(color: scheme.outlineVariant)
        : BorderSide.none;
    final shape = mornye
        ? RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(size * 0.225),
            side: side,
          )
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(size * 20 / 64),
            side: side,
          );
    // The tile gives under the finger, as the color swatches beside it.
    final face = PhonePressGive(
      child: Material(
        color: icon.background,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashColor: mornye ? Colors.transparent : null,
          highlightColor: mornye ? Colors.transparent : null,
          child: SizedBox.square(
            dimension: size,
            child: icon == AppIconVariant.holiday
                ? Image.asset(
                    _holiday,
                    cacheHeight: (size * scale).ceil().clamp(1, 256),
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.medium,
                  )
                : Center(
                    child: Image.asset(
                      _mark,
                      height: markHeight,
                      cacheHeight: markPixels,
                      gaplessPlayback: true,
                      color: icon.mark,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
          ),
        ),
      ),
    );
    // A check on a white disc, as on the color swatches, in the corner so
    // the chosen icon stays in view; in the icon's own color, which reads
    // in dark mode too. The white icon swaps the two. Mornye uses its check
    // circle.
    final badge = Container(
      padding: EdgeInsets.all(mornye ? 1 : 3),
      decoration: BoxDecoration(
        color: white && !mornye ? icon.mark : Colors.white,
        shape: BoxShape.circle,
      ),
      child: mornye
          ? AppIcon(Icons.check_circle, size: 18, color: scheme.primary)
          : AppIcon(Icons.check, size: 14, color: icon.background),
    );
    final grow = AppMotion.spatialFast(
      context,
      _still,
      mornye: MornyeMotion.fast,
    );
    final fade = AppMotion.effectsFast(
      context,
      _still,
      mornye: MornyeMotion.effectsFast,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            face,
            PositionedDirectional(
              end: size * 0.05,
              bottom: size * 0.05,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: fade.duration,
                  curve: fade.curve,
                  child: AnimatedScale(
                    scale: selected ? 1 : 0.6,
                    duration: grow.duration,
                    curve: grow.curve,
                    child: badge,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
