import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/lyrics_ai_translation_page.dart';
import 'package:mornye/screens/settings/lyrics_provider_priority_page.dart';
import 'package:mornye/services/lyrics_ai_client.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/lyrics_provider_names.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/lyrics_size_setting.dart';

class LyricsSettingsPage extends ConsumerWidget {
  const LyricsSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final outputOffsets = ref.watch(lyricsOutputOffsetsProvider);
    final android = defaultTargetPlatform == TargetPlatform.android;
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    final extensionProviderNames = <String, String>{
      for (final extension in ref.watch(extensionProvider).extensions)
        'extension:${extension.id.toLowerCase()}': extension.displayName,
    };
    final aiProvider = LyricsAiProvider.fromId(settings.lyricsAiProvider);
    final aiReady = lyricsAiReady(
      settings,
      ref.watch(lyricsAiKeyProvider(aiProvider.id)).value ?? '',
    );

    return PopScope(
      canPop: true,
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.settingsLyrics),

            ...settingsSectionSlivers(
              title: context.l10n.sectionLyrics,
              connected: true,
              children: [
                // How the built-in player shows lyrics; another app has its
                // own lyrics view.
                if (settings.usesBuiltInPlayer) ...[
                  const LyricsSizeSetting(),
                  // Lyrics blur only where the player draws it.
                  if (context.isMornye && ref.watch(mornyeLiquidGlassProvider))
                    const LyricsBlurSetting(),
                  const LyricsOffsetSetting(),
                  SettingsSwitchItem(
                    icon: Icons.light_mode_outlined,
                    title: context.l10n.lyricsKeepScreenOn,
                    subtitle: context.l10n.lyricsKeepScreenOnSubtitle,
                    value: settings.keepScreenOnLyrics,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setKeepScreenOnLyrics(value),
                  ),
                  if (android || ios) ...[
                    SettingsSwitchItem(
                      icon: Icons.screen_lock_portrait_outlined,
                      title: context.l10n.lyricsLockScreen,
                      subtitle: ios
                          ? context.l10n.lyricsLockScreenSubtitleIos
                          : context.l10n.lyricsLockScreenSubtitle,
                      value: settings.lockScreenLyrics,
                      onChanged: (value) => ref
                          .read(settingsProvider.notifier)
                          .setLockScreenLyrics(value),
                    ),
                    _lockScreenPreference(context, ref, settings),
                    SettingsSwitchItem(
                      key: const ValueKey('lock-screen-lyrics-keep-title'),
                      icon: Icons.title_rounded,
                      title: context.l10n.lyricsLockScreenKeepTitle,
                      subtitle: [
                        context.l10n.lyricsLockScreenKeepTitleSubtitle,
                        if (!settings.lockScreenLyrics)
                          context.l10n.lyricsSettingNeedsSwitch(
                            context.l10n.lyricsLockScreen,
                          ),
                      ].join('\n\n'),
                      value: settings.lockScreenLyricsKeepTitle,
                      enabled: settings.lockScreenLyrics,
                      onChanged: (value) => ref
                          .read(settingsProvider.notifier)
                          .setLockScreenLyricsKeepTitle(value),
                    ),
                  ],
                  // iOS shows the line wherever Mornye is in the background.
                  if (android)
                    SettingsSwitchItem(
                      key: const ValueKey('lock-screen-lyrics-notification'),
                      icon: Icons.notifications_outlined,
                      title: context.l10n.lyricsLockScreenNotification,
                      subtitle: [
                        context.l10n.lyricsLockScreenNotificationSubtitle,
                        if (!settings.lockScreenLyrics)
                          context.l10n.lyricsSettingNeedsSwitch(
                            context.l10n.lyricsLockScreen,
                          ),
                      ].join('\n\n'),
                      value: settings.lockScreenLyricsInNotification,
                      enabled: settings.lockScreenLyrics,
                      onChanged: (value) => ref
                          .read(settingsProvider.notifier)
                          .setLockScreenLyricsInNotification(value),
                    ),
                  if (android || ios)
                    SettingsSwitchItem(
                      key: const ValueKey('lock-screen-lyrics-widget'),
                      icon: Icons.widgets_outlined,
                      title: context.l10n.lyricsLockScreenWidget,
                      subtitle: [
                        context.l10n.lyricsLockScreenWidgetSubtitle,
                        if (!settings.lockScreenLyrics)
                          context.l10n.lyricsSettingNeedsSwitch(
                            context.l10n.lyricsLockScreen,
                          ),
                      ].join('\n\n'),
                      value: settings.lockScreenLyricsInWidget,
                      enabled: settings.lockScreenLyrics,
                      onChanged: (value) => ref
                          .read(settingsProvider.notifier)
                          .setLockScreenLyricsInWidget(value),
                    ),
                  SettingsSwitchItem(
                    key: const ValueKey('lyric-snippet-preview'),
                    icon: Icons.lyrics_outlined,
                    title: context.l10n.lyricsPlayerPreview,
                    subtitle: context.l10n.lyricsPlayerPreviewSubtitle,
                    value: settings.playerShowLyricSnippet,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setPlayerShowLyricSnippet(value),
                  ),
                  SettingsSwitchItem(
                    key: const ValueKey('lyric-snippet-translation'),
                    icon: Icons.translate_rounded,
                    title: context.l10n.lyricsPlayerPreviewTranslation,
                    subtitle: [
                      context.l10n.lyricsPlayerPreviewTranslationSubtitle,
                      if (!settings.playerShowLyricSnippet)
                        context.l10n.lyricsSettingNeedsSwitch(
                          context.l10n.lyricsPlayerPreview,
                        ),
                    ].join('\n\n'),
                    value: settings.playerLyricSnippetTranslation,
                    enabled: settings.playerShowLyricSnippet,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setPlayerLyricSnippetTranslation(value),
                  ),
                  SettingsSwitchItem(
                    key: const ValueKey('lyrics-romanize'),
                    icon: Icons.record_voice_over_outlined,
                    title: context.l10n.lyricsRomanize,
                    subtitle: context.l10n.lyricsRomanizeSubtitle,
                    value: settings.lyricsRomanize,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setLyricsRomanize(value),
                  ),
                  SettingsSwitchItem(
                    key: const ValueKey('lyrics-romanized-main-line'),
                    icon: Icons.swap_vert_rounded,
                    title: context.l10n.lyricsRomanizedMainLine,
                    subtitle: context.l10n.lyricsRomanizedMainLineSubtitle,
                    value: settings.lyricsRomanizedMainLine,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setLyricsRomanizedMainLine(value),
                  ),
                ],
                SettingsItem(
                  key: const ValueKey('lyrics-ai-translation'),
                  icon: Icons.auto_awesome_outlined,
                  title: context.l10n.lyricsAiTranslation,
                  subtitle: aiReady
                      ? lyricsAiProviderName(context.l10n, aiProvider)
                      : context.l10n.lyricsAiTranslationOff,
                  onTap: () => pushPage<void>(
                    context,
                    (_) => const LyricsAiTranslationPage(),
                  ),
                ),
                SettingsSwitchItem(
                  icon: Icons.subtitles_outlined,
                  title: context.l10n.optionsEmbedLyrics,
                  subtitle: settings.embedMetadata
                      ? context.l10n.optionsEmbedLyricsSubtitle
                      : context.l10n.downloadEmbedLyricsDisabled,
                  value: settings.embedLyrics,
                  enabled: settings.embedMetadata,
                  onChanged: (value) =>
                      ref.read(settingsProvider.notifier).setEmbedLyrics(value),
                  showDivider: settings.embedMetadata && settings.embedLyrics,
                ),
                if (settings.embedMetadata && settings.embedLyrics) ...[
                  SettingsChoiceItem<String>(
                    icon: Icons.lyrics_outlined,
                    title: context.l10n.lyricsMode,
                    description: context.l10n.lyricsModeDescription,
                    subtitle: _getLyricsModeLabel(context, settings.lyricsMode),
                    selected: settings.lyricsMode,
                    choices: _lyricsModeChoices(context),
                    onSelected: ref
                        .read(settingsProvider.notifier)
                        .setLyricsMode,
                  ),
                  SettingsItem(
                    icon: Icons.source_outlined,
                    title: context.l10n.lyricsProvidersTitle,
                    subtitle: _getLyricsProvidersSubtitle(
                      context,
                      settings.lyricsProviders,
                      extensionProviderNames,
                    ),
                    onTap: () => pushPage<void>(
                      context,
                      (_) => const LyricsProviderPriorityPage(),
                    ),
                  ),
                  SettingsSwitchItem(
                    key: const ValueKey('lyrics-prefer-best-timing'),
                    icon: Icons.timer_outlined,
                    title: context.l10n.lyricsPreferBestTiming,
                    subtitle: settings.lyricsPreferBestTiming
                        ? context.l10n.lyricsPreferBestTimingEnabled
                        : context.l10n.lyricsPreferBestTimingDisabled,
                    value: settings.lyricsPreferBestTiming,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setLyricsPreferBestTiming(value),
                    showDivider: false,
                  ),
                ],
              ],
            ),

            // The outputs that keep their own lyrics timing, newest first.
            if (settings.usesBuiltInPlayer && outputOffsets.isNotEmpty)
              ...settingsSectionSlivers(
                title: context.l10n.lyricsOffsetOutputs,
                connected: true,
                children: [
                  for (final entry in outputOffsets.values.toList().reversed)
                    LyricsOutputOffsetItem(entry: entry),
                  if (ref.watch(
                        themeProvider.select((theme) => theme.lyricsOffsetMs),
                      ) !=
                      0)
                    const LyricsOtherOutputsItem(),
                ],
              ),

            if (settings.embedMetadata && settings.embedLyrics)
              ...settingsSectionSlivers(
                title: context.l10n.sectionLyricsProviderOptions,
                children: [
                  SettingsSwitchItem(
                    icon: Icons.translate_outlined,
                    title: context.l10n.downloadNeteaseIncludeTranslation,
                    subtitle: settings.lyricsIncludeTranslationNetease
                        ? context.l10n.downloadNeteaseIncludeTranslationEnabled
                        : context
                              .l10n
                              .downloadNeteaseIncludeTranslationDisabled,
                    value: settings.lyricsIncludeTranslationNetease,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setLyricsIncludeTranslationNetease(value),
                  ),
                  SettingsSwitchItem(
                    icon: Icons.text_fields_outlined,
                    title: context.l10n.downloadNeteaseIncludeRomanization,
                    subtitle: settings.lyricsIncludeRomanizationNetease
                        ? context.l10n.downloadNeteaseIncludeRomanizationEnabled
                        : context
                              .l10n
                              .downloadNeteaseIncludeRomanizationDisabled,
                    value: settings.lyricsIncludeRomanizationNetease,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setLyricsIncludeRomanizationNetease(value),
                  ),
                  SettingsSwitchItem(
                    icon: Icons.record_voice_over_outlined,
                    title: context.l10n.downloadAppleQqMultiPerson,
                    subtitle: settings.lyricsMultiPersonWordByWord
                        ? context.l10n.downloadAppleQqMultiPersonEnabled
                        : context.l10n.downloadAppleQqMultiPersonDisabled,
                    value: settings.lyricsMultiPersonWordByWord,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setLyricsMultiPersonWordByWord(value),
                  ),
                  SettingsSwitchItem(
                    icon: Icons.graphic_eq_outlined,
                    title: context.l10n.downloadAppleElrcWordSync,
                    subtitle: settings.lyricsAppleElrcWordSync
                        ? context.l10n.downloadAppleElrcWordSyncEnabled
                        : context.l10n.downloadAppleElrcWordSyncDisabled,
                    value: settings.lyricsAppleElrcWordSync,
                    onChanged: (value) => ref
                        .read(settingsProvider.notifier)
                        .setLyricsAppleElrcWordSync(value),
                  ),
                  SettingsItem(
                    icon: Icons.language_outlined,
                    title: context.l10n.downloadMusixmatchLanguage,
                    subtitle: settings.musixmatchLanguage.isEmpty
                        ? context.l10n.downloadMusixmatchLanguageAuto
                        : settings.musixmatchLanguage.toUpperCase(),
                    onTap: () => _showMusixmatchLanguagePicker(
                      context,
                      ref,
                      settings.musixmatchLanguage,
                    ),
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

  String _getLyricsModeLabel(BuildContext context, String mode) {
    switch (mode) {
      case 'external':
        return context.l10n.lyricsModeExternal;
      case 'both':
        return context.l10n.lyricsModeBoth;
      default:
        return context.l10n.lyricsModeEmbed;
    }
  }

  String _getLyricsProvidersSubtitle(
    BuildContext context,
    List<String> providers,
    Map<String, String> extensionProviderNames,
  ) {
    if (providers.isEmpty) return context.l10n.downloadProvidersNoneEnabled;
    return providers
        .map(
          (provider) =>
              lyricsProviderDisplayName(provider, extensionProviderNames),
        )
        .join(' > ');
  }

  Widget _lockScreenPreference(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
  ) {
    final l10n = context.l10n;
    final enabled = settings.lockScreenLyrics;
    final selected = settings.lockScreenLyricsPreference;
    final choices = <AppChoice<LockScreenLyricsPreference>>[
      AppChoice(
        LockScreenLyricsPreference.original,
        Icons.lyrics_outlined,
        l10n.lyricsOriginal,
      ),
      AppChoice(
        LockScreenLyricsPreference.romanization,
        Icons.record_voice_over_outlined,
        l10n.lyricsRomanization,
      ),
      AppChoice(
        LockScreenLyricsPreference.translation,
        Icons.translate_rounded,
        l10n.lyricsAiSectionTranslation,
      ),
    ];
    return SettingsDimmed(
      enabled: enabled,
      child: SettingsChoiceItem<LockScreenLyricsPreference>(
        key: const ValueKey('lock-screen-lyrics-preference'),
        icon: Icons.translate_rounded,
        title: l10n.lyricsLockScreenPreference,
        description: l10n.lyricsLockScreenPreferenceDescription,
        subtitle: enabled
            ? null
            : [
                choices.firstWhere((choice) => choice.value == selected).title,
                l10n.lyricsSettingNeedsSwitch(l10n.lyricsLockScreen),
              ].join('\n\n'),
        selected: selected,
        choices: choices,
        enabled: enabled,
        onSelected: ref
            .read(settingsProvider.notifier)
            .setLockScreenLyricsPreference,
      ),
    );
  }

  List<AppChoice<String>> _lyricsModeChoices(BuildContext context) => [
    AppChoice(
      'embed',
      Icons.audiotrack,
      context.l10n.lyricsModeEmbed,
      subtitle: context.l10n.lyricsModeEmbedSubtitle,
    ),
    AppChoice(
      'external',
      Icons.insert_drive_file_outlined,
      context.l10n.lyricsModeExternal,
      subtitle: context.l10n.lyricsModeExternalSubtitle,
    ),
    AppChoice(
      'both',
      Icons.library_music_outlined,
      context.l10n.lyricsModeBoth,
      subtitle: context.l10n.lyricsModeBothSubtitle,
    ),
  ];

  void _showMusixmatchLanguagePicker(
    BuildContext context,
    WidgetRef ref,
    String currentLanguage,
  ) {
    final controller = TextEditingController(text: currentLanguage);

    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.downloadMusixmatchLanguage,
      subtitle: context.l10n.downloadMusixmatchLanguageDesc,
      builder: (context, scrollController) => SingleChildScrollView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: controller,
              textInputAction: TextInputAction.done,
              label: context.l10n.downloadMusixmatchLanguageCode,
              hint: context.l10n.downloadMusixmatchLanguageHint,
            ),
            const SizedBox(height: 16),
            Builder(
              builder: (context) {
                final actions = [
                  AppDialogAction(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.l10n.dialogCancel),
                  ),
                  AppDialogAction(
                    onPressed: () {
                      ref
                          .read(settingsProvider.notifier)
                          .setMusixmatchLanguage('');
                      Navigator.pop(context);
                    },
                    child: Text(context.l10n.downloadMusixmatchAuto),
                  ),
                  AppDialogAction(
                    filled: true,
                    onPressed: () {
                      final normalized = controller.text
                          .trim()
                          .toLowerCase()
                          .replaceAll(RegExp(r'[^a-z0-9\-_]'), '');
                      ref
                          .read(settingsProvider.notifier)
                          .setMusixmatchLanguage(normalized);
                      Navigator.pop(context);
                    },
                    child: Text(context.l10n.dialogSave),
                  ),
                ];
                return context.isMornye
                    ? Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: actions,
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          actions[0],
                          const SizedBox(width: 8),
                          actions[1],
                          const SizedBox(width: 8),
                          actions[2],
                        ],
                      );
              },
            ),
          ],
        ),
      ),
    );
  }
}
