import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/constants/language_choices.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/home_layout_page.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/transition_snapshot.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_percent_slider.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_appearance.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/custom_font_setting.dart';
import 'package:mornye/widgets/desktop/desktop_window_controls.dart';
import 'package:mornye/widgets/slider_value_header.dart';

part 'appearance_settings_page_widgets.dart';

class AppearanceSettingsPage extends ConsumerWidget {
  const AppearanceSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A Material phone gets short groups, each led by a drawing of it.
    if (materialPhoneLayout(context)) return const _AppearancePhonePage();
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

    final typeAndMotion = <Widget>[
      SettingsSwitchItem(
        icon: Icons.font_download_outlined,
        title: context.l10n.appearanceUseSystemFont,
        subtitle: context.l10n.appearanceUseSystemFontSubtitle,
        value: themeSettings.useSystemFont,
        onChanged: ref.read(themeProvider.notifier).setUseSystemFont,
      ),
      SettingsSwitchItem(
        icon: Icons.animation,
        title: context.l10n.appearanceHeroAnimations,
        subtitle: context.l10n.appearanceHeroAnimationsSubtitle,
        value: settings.heroAnimationsEnabled,
        onChanged: (value) =>
            ref.read(settingsProvider.notifier).setHeroAnimationsEnabled(value),
      ),
      const _AnimationSpeedSlider(),
      const CustomFontSetting(),
      SettingsSwitchItem(
        icon: Icons.blur_on,
        title: context.l10n.appearanceForceBlur,
        subtitle: context.l10n.appearanceForceBlurSubtitle,
        value: settings.forceBackdropBlur,
        onChanged: (value) =>
            ref.read(settingsProvider.notifier).setForceBackdropBlur(value),
        showDivider: false,
      ),
    ];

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
              child: SettingsGroup(connected: true, children: typeAndMotion),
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

/// Appearance on a Material phone: short groups, each led by a drawing that
/// follows its options. Type and motion wait behind Advanced.
class _AppearancePhonePage extends ConsumerStatefulWidget {
  const _AppearancePhonePage();

  @override
  ConsumerState<_AppearancePhonePage> createState() =>
      _AppearancePhonePageState();
}

class _AppearancePhonePageState extends ConsumerState<_AppearancePhonePage> {
  /// The interface size while its slider moves, so the drawing follows the
  /// finger before the app takes the new size.
  final _sizeDraft = ValueNotifier<double?>(null);

  @override
  void dispose() {
    _sizeDraft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = ref.watch(themeProvider);
    final themes = ref.read(themeProvider.notifier);
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (
          heroAnimationsEnabled: s.heroAnimationsEnabled,
          forceBackdropBlur: s.forceBackdropBlur,
          locale: s.locale,
          hideStatusBar: s.hideStatusBar,
          historyViewMode: s.historyViewMode,
          usesBuiltInPlayer: s.usesBuiltInPlayer,
          homeContinueListening: s.homeContinueListening,
          homeRecommendations: s.homeRecommendations,
          interfaceScale: s.interfaceScale,
        ),
      ),
    );
    final notifier = ref.read(settingsProvider.notifier);
    final mornye = theme.style == AppThemeStyle.mornye;
    // The font the app is drawn in, named under its sample.
    final fontName = theme.customFontId.isNotEmpty
        ? theme.customFontName
        : theme.useSystemFont
        ? null
        : AppTheme.bundledFontFamily;
    SliverToBoxAdapter box(Widget child) => SliverToBoxAdapter(child: child);
    SliverToBoxAdapter header(String title) =>
        box(SettingsSectionHeader(title: title));

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.appearanceTitle),
          header(l10n.appearanceStyle),
          box(
            SettingsRevealGroup(
              children: [
                SettingsPreviewRow(
                  height: 112,
                  child: AppStylePreview(mornye: mornye),
                ),
                for (final style in AppThemeStyle.values)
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
                      selected: theme.style == style,
                      icon: Icons.check_circle,
                    ),
                    selected: theme.style == style,
                    onTap: () => themes.setStyle(style),
                  ),
              ],
            ),
          ),
          header(l10n.sectionTheme),
          box(
            SettingsRevealGroup(
              children: [
                SettingsPreviewRow(
                  height: 104,
                  child: ThemeModePreview(
                    mode: theme.themeMode,
                    black: theme.useAmoled,
                  ),
                ),
                _ThemeModeSelector(
                  currentMode: theme.themeMode,
                  onChanged: themes.setThemeMode,
                ),
                // Pure black only shows in the dark.
                SettingsReveal(
                  visible: Theme.of(context).brightness == Brightness.dark,
                  child: SettingsSwitchItem(
                    icon: Icons.brightness_2,
                    title: l10n.appearanceAmoledDark,
                    subtitle: l10n.appearanceAmoledDarkSubtitle,
                    value: theme.useAmoled,
                    onChanged: themes.setUseAmoled,
                  ),
                ),
              ],
            ),
          ),
          header(l10n.sectionColor),
          box(
            SettingsRevealGroup(
              children: [
                _appearancePreview(
                  ref,
                  child: const _ThemePreviewCard(inGroup: true),
                ),
                SettingsSwitchItem(
                  icon: Icons.wallpaper,
                  title: l10n.appearanceDynamicColor,
                  subtitle: l10n.appearanceDynamicColorSubtitle,
                  value: theme.useDynamicColor,
                  onChanged: themes.setUseDynamicColor,
                ),
                SettingsReveal(
                  visible: !theme.useDynamicColor,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: _ColorPalettePicker(
                      currentColor: theme.seedColorValue,
                      onColorSelected: themes.setSeedColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          header(l10n.sectionLanguage),
          box(
            SettingsGroup(
              connected: true,
              children: [
                _LanguageSelector(
                  currentLocale: settings.locale,
                  onChanged: notifier.setLocale,
                ),
              ],
            ),
          ),
          header(l10n.sectionLayout),
          box(
            SettingsRevealGroup(
              children: [
                SettingsPreviewRow(
                  // At 100% its phones match the App Style phones.
                  height: 132,
                  child: ValueListenableBuilder<double?>(
                    valueListenable: _sizeDraft,
                    builder: (context, draft, _) => LayoutPreview(
                      size: draft ?? settings.interfaceScale,
                      applied: settings.interfaceScale,
                      statusBar: !settings.hideStatusBar,
                      grid: settings.historyViewMode == 'grid',
                    ),
                  ),
                ),
                _PhoneInterfaceSize(draft: _sizeDraft),
                SettingsSwitchItem(
                  key: const ValueKey('hide-status-bar'),
                  icon: Icons.fullscreen,
                  title: l10n.appearanceHideStatusBar,
                  subtitle: l10n.appearanceHideStatusBarSubtitle,
                  value: settings.hideStatusBar,
                  onChanged: notifier.setHideStatusBar,
                ),
                _HistoryViewSelector(
                  currentMode: settings.historyViewMode,
                  onChanged: notifier.setHistoryViewMode,
                ),
              ],
            ),
          ),
          header(l10n.navHome),
          box(
            SettingsRevealGroup(
              children: [
                const SettingsPreviewRow(
                  height: 120,
                  child: _HomeSectionsPreview(),
                ),
                if (settings.usesBuiltInPlayer)
                  SettingsSwitchItem(
                    key: const ValueKey('home-continue-listening'),
                    icon: Icons.play_circle_outline,
                    title: l10n.homeContinueListening,
                    subtitle: l10n.appearanceContinueListeningSubtitle,
                    value: settings.homeContinueListening,
                    onChanged: notifier.setHomeContinueListening,
                  ),
                SettingsSwitchItem(
                  key: const ValueKey('home-recommendations'),
                  icon: Icons.auto_awesome_outlined,
                  title: l10n.homeRecommendedForYou,
                  subtitle: l10n.appearanceRecommendationsSubtitle,
                  value: settings.homeRecommendations,
                  onChanged: notifier.setHomeRecommendations,
                ),
                SettingsItem(
                  key: const ValueKey('home-edit'),
                  icon: Icons.tune,
                  title: l10n.homeEdit,
                  subtitle: l10n.homeEditSubtitle,
                  onTap: () =>
                      pushPage<void>(context, (_) => const HomeLayoutPage()),
                ),
              ],
            ),
          ),
          // Type and motion: a group of its own, closed until asked for.
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          box(
            SettingsRevealGroup(
              advancedLabels: [
                l10n.appearanceUseSystemFont,
                l10n.appearanceCustomFont,
                l10n.appearanceAnimationSpeed,
                l10n.appearanceForceBlur,
              ],
              advanced: [
                _WithPreview(
                  preview: SettingsPreviewRow(
                    height: 44,
                    child: FontSamplePreview(
                      sample: l10n.appearanceFontSample,
                      name: fontName,
                    ),
                  ),
                  child: SettingsSwitchItem(
                    icon: Icons.font_download_outlined,
                    title: l10n.appearanceUseSystemFont,
                    subtitle: l10n.appearanceUseSystemFontSubtitle,
                    value: theme.useSystemFont,
                    onChanged: themes.setUseSystemFont,
                  ),
                ),
                const CustomFontSetting(),
                SettingsSwitchItem(
                  icon: Icons.animation,
                  title: l10n.appearanceHeroAnimations,
                  subtitle: l10n.appearanceHeroAnimationsSubtitle,
                  value: settings.heroAnimationsEnabled,
                  onChanged: notifier.setHeroAnimationsEnabled,
                ),
                const _PhoneAnimationSpeed(),
                _WithPreview(
                  preview: SettingsPreviewRow(
                    height: 56,
                    child: BlurPreview(
                      frosted: ref.watch(backdropBlurEnabledProvider),
                    ),
                  ),
                  child: SettingsSwitchItem(
                    icon: Icons.blur_on,
                    title: l10n.appearanceForceBlur,
                    subtitle: l10n.appearanceForceBlurShort,
                    value: settings.forceBackdropBlur,
                    onChanged: notifier.setForceBackdropBlur,
                  ),
                ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}
