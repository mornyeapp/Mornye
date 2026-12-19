import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/constants/language_choices.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/home_layout_page.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/transition_snapshot.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_percent_slider.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/custom_font_setting.dart';
import 'package:mornye/widgets/desktop/desktop_window_controls.dart';

part 'appearance_settings_page_widgets.dart';

class AppearanceSettingsPage extends ConsumerWidget {
  const AppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeSettings = ref.watch(themeProvider);
    // Returning from Edit Home only needs to refresh the settings shared
    // with this page. Moving or hiding other shelves leaves the preview alone.
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (
          heroAnimationsEnabled: s.heroAnimationsEnabled,
          forceBackdropBlur: s.forceBackdropBlur,
          locale: s.locale,
          hideStatusBar: s.hideStatusBar,
          historyViewMode: s.historyViewMode,
          desktopSongsTable: s.desktopSongsTable,
          usesBuiltInPlayer: s.usesBuiltInPlayer,
          homeContinueListening: s.homeContinueListening,
          homeRecommendations: s.homeRecommendations,
        ),
      ),
    );

    return PopScope(
      canPop: true,
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.appearanceTitle),

            if (isDesktopPlatform)
              const SliverToBoxAdapter(
                child: SettingsGroup(children: [DesktopWindowModeSetting()]),
              ),

            ...settingsSectionSlivers(
              title: context.l10n.appearanceStyle,
              children: [
                for (final style in AppThemeStyle.values)
                  // The standard row, so the pair lines up with every other
                  // Settings row.
                  SettingsItem(
                    title: style == AppThemeStyle.mornye
                        ? 'Mornye'
                        : 'Material',
                    titleTrailing: style == AppThemeStyle.mornye
                        ? const BetaBadge()
                        : null,
                    icon: style == AppThemeStyle.mornye
                        ? Icons.music_note_outlined
                        : Icons.palette_outlined,
                    trailing: SettingsChoiceMark(
                      selected: themeSettings.style == style,
                      icon: Icons.check_circle,
                    ),
                    selected: themeSettings.style == style,
                    onTap: () =>
                        ref.read(themeProvider.notifier).setStyle(style),
                    showDivider: style != AppThemeStyle.values.last,
                  ),
              ],
            ),

            // The preview draws a phone's tab bar, which the desktop window
            // does not have, so a computer's Settings leaves it out.
            if (!MornyeSettingsForm.of(context) &&
                !MornyeSettingsTheme.desktopList(context))
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 16 + wideListInset(context),
                    vertical: 8,
                  ),
                  child: _appearancePreview(ref, child: _ThemePreviewCard()),
                ),
              ),

            if (themeSettings.style == AppThemeStyle.mornye)
              ...settingsSectionSlivers(
                title: context.l10n.sectionColor,
                children: [
                  _MornyeAccentPicker(
                    selected: themeSettings.mornyeAccent,
                    onChanged: ref.read(themeProvider.notifier).setMornyeAccent,
                  ),
                  const _MornyeGlassClaritySlider(),
                  if (usesMornyePhoneGlassSettings)
                    SettingsSwitchItem(
                      key: const ValueKey('mornye-full-liquid-glass'),
                      title: context.l10n.appearanceFullLiquidGlass,
                      subtitle: context.l10n.appearanceFullLiquidGlassSubtitle,
                      value: themeSettings.mornyeFullLiquidGlass,
                      onChanged: ref
                          .read(themeProvider.notifier)
                          .setMornyeFullLiquidGlass,
                    ),
                  SettingsSwitchItem(
                    key: const ValueKey('mornye-glass-outlines'),
                    icon: Icons.rounded_corner,
                    title: context.l10n.appearanceGlassOutlines,
                    subtitle: context.l10n.appearanceGlassOutlinesSubtitle,
                    value: themeSettings.mornyeGlassOutlines,
                    onChanged: ref
                        .read(themeProvider.notifier)
                        .setMornyeGlassOutlines,
                    showDivider: false,
                  ),
                ],
              )
            else ...[
              ...settingsSectionSlivers(
                title: context.l10n.sectionColor,
                children: [
                  SettingsSwitchItem(
                    icon: Icons.wallpaper,
                    title: context.l10n.appearanceDynamicColor,
                    subtitle: context.l10n.appearanceDynamicColorSubtitle,
                    value: themeSettings.useDynamicColor,
                    onChanged: (value) => ref
                        .read(themeProvider.notifier)
                        .setUseDynamicColor(value),
                    showDivider: false,
                  ),
                ],
              ),
              if (!themeSettings.useDynamicColor)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      16 + wideListInset(context),
                      12,
                      16 + wideListInset(context),
                      0,
                    ),
                    child: _ColorPalettePicker(
                      currentColor: themeSettings.seedColorValue,
                      onColorSelected: (color) =>
                          ref.read(themeProvider.notifier).setSeedColor(color),
                    ),
                  ),
                ),
            ],

            ...settingsSectionSlivers(
              title: context.l10n.sectionTheme,
              connected: true,
              children: [
                _ThemeModeSelector(
                  currentMode: themeSettings.themeMode,
                  onChanged: (mode) =>
                      ref.read(themeProvider.notifier).setThemeMode(mode),
                ),
                // Mornye phones are black in the dark already; a Mornye
                // computer is graphite unless this is on.
                if ((themeSettings.style == AppThemeStyle.material ||
                        isDesktopPlatform) &&
                    Theme.of(context).brightness == Brightness.dark)
                  SettingsSwitchItem(
                    icon: Icons.brightness_2,
                    title: context.l10n.appearanceAmoledDark,
                    subtitle: context.l10n.appearanceAmoledDarkSubtitle,
                    value: themeSettings.useAmoled,
                    onChanged: (value) =>
                        ref.read(themeProvider.notifier).setUseAmoled(value),
                    showDivider: false,
                  ),
              ],
            ),

            SliverToBoxAdapter(
              child: SettingsGroup(
                connected: true,
                children: [
                  SettingsSwitchItem(
                    icon: Icons.font_download_outlined,
                    title: context.l10n.appearanceUseSystemFont,
                    subtitle: context.l10n.appearanceUseSystemFontSubtitle,
                    value: themeSettings.useSystemFont,
                    onChanged: ref
                        .read(themeProvider.notifier)
                        .setUseSystemFont,
                  ),
                  SettingsSwitchItem(
                    icon: Icons.animation,
                    title: context.l10n.appearanceHeroAnimations,
                    subtitle: context.l10n.appearanceHeroAnimationsSubtitle,
                    value: settings.heroAnimationsEnabled,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setHeroAnimationsEnabled(value),
                  ),
                  const _AnimationSpeedSlider(),
                  const CustomFontSetting(),
                  SettingsSwitchItem(
                    icon: Icons.blur_on,
                    title: context.l10n.appearanceForceBlur,
                    subtitle: context.l10n.appearanceForceBlurSubtitle,
                    value: settings.forceBackdropBlur,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setForceBackdropBlur(value),
                    showDivider: false,
                  ),
                ],
              ),
            ),

            ...settingsSectionSlivers(
              title: context.l10n.sectionLanguage,
              connected: true,
              children: [
                _LanguageSelector(
                  currentLocale: settings.locale,
                  onChanged: (locale) =>
                      ref.read(settingsProvider.notifier).setLocale(locale),
                ),
              ],
            ),

            ...settingsSectionSlivers(
              title: context.l10n.sectionLayout,
              connected: true,
              children: [
                const _InterfaceSizeSlider(),
                // A desktop window has no status bar.
                if (!isDesktopPlatform)
                  SettingsSwitchItem(
                    key: const ValueKey('hide-status-bar'),
                    icon: Icons.fullscreen,
                    title: context.l10n.appearanceHideStatusBar,
                    subtitle: context.l10n.appearanceHideStatusBarSubtitle,
                    value: settings.hideStatusBar,
                    onChanged: ref
                        .read(settingsProvider.notifier)
                        .setHideStatusBar,
                  ),
                _HistoryViewSelector(
                  currentMode: settings.historyViewMode,
                  onChanged: (mode) => ref
                      .read(settingsProvider.notifier)
                      .setHistoryViewMode(mode),
                ),
                // Only Mornye on a computer has the striped Songs table.
                if (isDesktopPlatform && context.isMornye)
                  SettingsSwitchItem(
                    key: const ValueKey('desktop-songs-table'),
                    icon: Icons.table_rows_outlined,
                    title: context.l10n.appearanceDesktopSongsTable,
                    subtitle: context.l10n.appearanceDesktopSongsTableSubtitle,
                    value: settings.desktopSongsTable,
                    onChanged: ref
                        .read(settingsProvider.notifier)
                        .setDesktopSongsTable,
                  ),
                if (settings.usesBuiltInPlayer &&
                    defaultTargetPlatform == TargetPlatform.android &&
                    !isAndroidTv)
                  SettingsItem(
                    key: const ValueKey('player-widget-settings'),
                    icon: Icons.widgets_outlined,
                    title: context.l10n.appearancePlayerWidget,
                    subtitle: context.l10n.appearancePlayerWidgetSubtitle,
                    onTap: () async {
                      final opened =
                          await PlatformBridge.openPlayerWidgetSettings();
                      if (opened || !context.mounted) return;
                      showAppSnackBar(
                        context,
                        content: Text(
                          context.l10n.appearancePlayerWidgetUnavailable,
                        ),
                      );
                    },
                  ),
                if (settings.usesBuiltInPlayer)
                  SettingsSwitchItem(
                    key: const ValueKey('home-continue-listening'),
                    icon: Icons.play_circle_outline,
                    title: context.l10n.homeContinueListening,
                    subtitle: context.l10n.appearanceContinueListeningSubtitle,
                    value: settings.homeContinueListening,
                    onChanged: ref
                        .read(settingsProvider.notifier)
                        .setHomeContinueListening,
                  ),
                SettingsSwitchItem(
                  key: const ValueKey('home-recommendations'),
                  icon: Icons.auto_awesome_outlined,
                  title: context.l10n.homeRecommendedForYou,
                  subtitle: context.l10n.appearanceRecommendationsSubtitle,
                  value: settings.homeRecommendations,
                  onChanged: ref
                      .read(settingsProvider.notifier)
                      .setHomeRecommendations,
                ),
                SettingsItem(
                  key: const ValueKey('home-edit'),
                  icon: Icons.tune,
                  title: context.l10n.homeEdit,
                  subtitle: context.l10n.homeEditSubtitle,
                  onTap: () =>
                      pushPage<void>(context, (_) => const HomeLayoutPage()),
                  showDivider: false,
                ),
              ],
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 32)),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }
}
