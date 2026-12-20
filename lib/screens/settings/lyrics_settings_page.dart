import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart' show kMaxLyricsOffsetMs;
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
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/lyrics_provider_names.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/lyrics_options_button.dart';
import 'package:mornye/widgets/lyrics_size_setting.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_previews_lyrics.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/slider_hold.dart' show SliderHoldScope;
import 'package:mornye/widgets/slider_value_header.dart';

/// A part of the Lyrics page that Material shows as a page of its own.
enum LyricsSettingsSection { view, line, downloads }

/// The part holding the row a Settings search result names by
/// [label], or null for a row on the Lyrics list itself.
LyricsSettingsSection? lyricsSectionFor(AppLocalizations l10n, String label) {
  const view = LyricsSettingsSection.view;
  const line = LyricsSettingsSection.line;
  const downloads = LyricsSettingsSection.downloads;
  return <String, LyricsSettingsSection>{
    l10n.lyricsTextSize: view,
    l10n.lyricsKeepScreenOn: view,
    l10n.lyricsRomanize: view,
    l10n.lyricsRomanizedMainLine: view,
    l10n.lyricsOffset: view,
    l10n.lyricsPlayerPreview: line,
    l10n.lyricsPlayerPreviewTranslation: line,
    l10n.lyricsLockScreen: line,
    l10n.lyricsLockScreenPreference: line,
    l10n.lyricsLockScreenKeepTitle: line,
    l10n.lyricsLockScreenNotification: line,
    l10n.lyricsLockScreenWidget: line,
    l10n.optionsEmbedLyrics: downloads,
    l10n.lyricsMode: downloads,
    l10n.lyricsProvidersTitle: downloads,
    l10n.lyricsPreferBestTiming: downloads,
    l10n.downloadNeteaseIncludeTranslation: downloads,
    l10n.downloadNeteaseIncludeRomanization: downloads,
    l10n.downloadAppleQqMultiPerson: downloads,
    l10n.downloadAppleElrcWordSync: downloads,
    l10n.downloadMusixmatchLanguage: downloads,
  }[label];
}

class LyricsSettingsPage extends ConsumerStatefulWidget {
  const LyricsSettingsPage({super.key, this.section});

  /// The part Material shows; null shows the list of parts. Mornye keeps
  /// every part on one page.
  final LyricsSettingsSection? section;

  @override
  ConsumerState<LyricsSettingsPage> createState() => _LyricsSettingsPageState();
}

class _LyricsSettingsPageState extends ConsumerState<LyricsSettingsPage> {
  /// The part a Settings search result lives in, which this page then
  /// shows in place of the list.
  LyricsSettingsSection? _searchSection;
  bool _searchResolved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_searchResolved) return;
    _searchResolved = true;
    final target = settingsSearchTargetOf(context);
    if (widget.section == null && target != null) {
      final section = lyricsSectionFor(context.l10n, target);
      _searchSection = section == LyricsSettingsSection.line && !_lockScreen
          ? LyricsSettingsSection.view
          : section;
    }
  }

  /// The settings of the current build. Rows read it, and so do their
  /// callbacks, which run outside build.
  late AppSettings _settings;
  AppSettings get settings => _settings;
  SettingsNotifier get notifier => ref.read(settingsProvider.notifier);
  bool get android => defaultTargetPlatform == TargetPlatform.android;
  bool get ios => defaultTargetPlatform == TargetPlatform.iOS;

  /// Whether the line part shows. A computer has no lock screen line, and
  /// its Now Playing draws no line under the cover.
  bool get _lockScreen => (android || ios) && !isDesktopPlatform;

  /// Material at every size: the list of parts and short descriptions.
  bool get _phone => materialRefreshedLayout(context);

  /// A row's description and its notes: Material takes the short
  /// description and a line each, Mornye keeps paragraphs.
  String _notes(String phone, String other, [List<String> notes = const []]) =>
      [_phone ? phone : other, ...notes].join(_phone ? '\n' : '\n\n');

  /// Downloads save lyrics, so their options apply.
  bool get savesLyrics => settings.embedMetadata && settings.embedLyrics;

  LyricsAiProvider get aiProvider =>
      LyricsAiProvider.fromId(settings.lyricsAiProvider);
  bool get aiReady => lyricsAiReady(
    settings,
    ref.watch(lyricsAiKeyProvider(aiProvider.id)).value ?? '',
  );

  @override
  Widget build(BuildContext context) {
    _settings = ref.watch(settingsProvider);
    // Material splits the page into a short list of smaller pages.
    if (_phone) return _buildPhone(context);
    return PopScope(
      canPop: true,
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.settingsLyrics),
            ..._allSlivers(),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// Every row on one page, as on a tablet, a computer and in Mornye.
  List<Widget> _allSlivers() => [
    ...settingsSectionSlivers(
      title: context.l10n.sectionLyrics,
      connected: true,
      children: [
        // How the built-in player shows lyrics; another app has its
        // own lyrics view.
        if (settings.usesBuiltInPlayer) ...[
          SettingsSearchTarget(
            label: context.l10n.lyricsTextSize,
            child: const LyricsSizeSetting(),
          ),
          // Lyrics blur only where the player draws it.
          if (context.isMornye && ref.watch(mornyeLiquidGlassProvider))
            const LyricsBlurSetting(),
          _timingRow(),
          _keepScreenOnRow(),
          if (android || ios) ...[
            _lockScreenRow(),
            _lockScreenPreference(context, ref, settings),
            _keepTitleRow(),
          ],
          // iOS shows the line wherever Mornye is in the background.
          if (android) _notificationRow(),
          if (android || ios) _widgetRow(),
          // The line sits under the phone player's cover only.
          if (!isDesktopPlatform) ...[
            _playerLineRow(),
            _playerLineTranslationRow(),
          ],
          _romanizeRow(),
          _romanizedMainLineRow(),
        ],
        _aiTranslationRow(),
        _embedLyricsRow(),
        if (savesLyrics) ...[
          _lyricsModeRow(),
          _providersRow(),
          _bestTimingRow(),
        ],
      ],
    ),

    ..._outputSlivers(),

    if (savesLyrics)
      ...settingsSectionSlivers(
        title: context.l10n.sectionLyricsProviderOptions,
        children: _providerOptionRows(),
      ),
  ];

  /// The outputs that keep their own lyrics timing, newest first.
  List<Widget> _outputSlivers() {
    final outputOffsets = ref.watch(lyricsOutputOffsetsProvider);
    if (!settings.usesBuiltInPlayer || outputOffsets.isEmpty) return const [];
    return settingsSectionSlivers(
      title: context.l10n.lyricsOffsetOutputs,
      connected: true,
      children: [
        for (final entry in outputOffsets.values.toList().reversed)
          LyricsOutputOffsetItem(entry: entry),
        if (ref.watch(themeProvider.select((theme) => theme.lyricsOffsetMs)) !=
            0)
          const LyricsOtherOutputsItem(),
      ],
    );
  }

  /// Material's page: the list of parts, or one part with its own title.
  Widget _buildPhone(BuildContext context) {
    final section = widget.section ?? _searchSection;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(
            title: section == null
                ? context.l10n.settingsLyrics
                : _sectionTitle(section),
          ),
          ...section == null ? _landingSlivers() : _sectionSlivers(section),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  String _sectionTitle(LyricsSettingsSection section) => switch (section) {
    LyricsSettingsSection.view => context.l10n.lyricsSettingsView,
    LyricsSettingsSection.line => context.l10n.lyricsSettingsLine,
    LyricsSettingsSection.downloads => context.l10n.lyricsSettingsDownloads,
  };

  void _openSection(LyricsSettingsSection section) => pushPage<void>(
    context,
    (_) => MornyeSettingsTheme(child: LyricsSettingsPage(section: section)),
  );

  List<Widget> _landingSlivers() {
    final l10n = context.l10n;
    SettingsCategoryRow part(
      LyricsSettingsSection section,
      IconData icon,
      String description,
    ) => SettingsCategoryRow(
      icon: icon,
      title: _sectionTitle(section),
      description: description,
      onTap: () => _openSection(section),
    );
    return [
      SliverToBoxAdapter(
        child: SettingsGroup(
          connected: true,
          children: [
            // Another app playing has its own lyrics view.
            if (settings.usesBuiltInPlayer) ...[
              part(
                LyricsSettingsSection.view,
                Icons.lyrics_outlined,
                l10n.lyricsSettingsViewHint,
              ),
              if (_lockScreen)
                part(
                  LyricsSettingsSection.line,
                  Icons.screen_lock_portrait_outlined,
                  l10n.lyricsSettingsLineHint,
                ),
            ],
            SettingsCategoryRow(
              key: const ValueKey('lyrics-ai-translation'),
              icon: Icons.auto_awesome_outlined,
              title: l10n.lyricsAiTranslation,
              description: aiReady
                  ? lyricsAiProviderName(l10n, aiProvider)
                  : l10n.lyricsAiTranslationOff,
              onTap: () => pushPage<void>(
                context,
                (_) => const LyricsAiTranslationPage(),
              ),
            ),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsGroup(
          connected: true,
          children: [
            part(
              LyricsSettingsSection.downloads,
              Icons.download_outlined,
              l10n.lyricsSettingsDownloadsHint,
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _sectionSlivers(LyricsSettingsSection section) =>
      switch (section) {
        LyricsSettingsSection.view => _viewSlivers(),
        LyricsSettingsSection.line => _lineSlivers(),
        LyricsSettingsSection.downloads => _downloadSlivers(),
      };

  List<Widget> _viewSlivers() {
    // Another app playing has its own lyrics view.
    if (!settings.usesBuiltInPlayer) return const [];
    return [
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            LyricsViewPreview(
              scale: ref.watch(
                themeProvider.select((theme) => theme.lyricsTextScale),
              ),
            ),
            _phoneTextSizeRow(),
            _keepScreenOnRow(),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            RomanizationPreview(
              romanize: settings.lyricsRomanize,
              mainLine: settings.lyricsRomanizedMainLine,
            ),
            _romanizeRow(),
            _romanizedMainLineRow(),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            LyricsTimingPreview(
              offsetMs: ref.watch(lyricsOutputOffsetMsProvider),
              maxOffsetMs: kMaxLyricsOffsetMs,
            ),
            _timingRow(),
          ],
        ),
      ),
      ..._outputSlivers(),
    ];
  }

  /// The player's line and its translation, with their drawing.
  Widget _playerLineSliver() => SliverToBoxAdapter(
    child: SettingsRevealGroup(
      children: [
        PlayerLyricLinePreview(
          line: settings.playerShowLyricSnippet,
          translation: settings.playerLyricSnippetTranslation,
        ),
        _playerLineRow(),
        SettingsReveal(
          visible: settings.playerShowLyricSnippet,
          child: _playerLineTranslationRow(),
        ),
      ],
    ),
  );

  List<Widget> _lineSlivers() {
    if (!settings.usesBuiltInPlayer) return const [];
    final lockScreen = settings.lockScreenLyrics;
    return [
      _playerLineSliver(),
      if (android || ios)
        SliverToBoxAdapter(
          child: SettingsRevealGroup(
            children: [
              LockScreenLyricsPreview(
                on: lockScreen,
                preference: settings.lockScreenLyricsPreference,
                keepTitle: settings.lockScreenLyricsKeepTitle,
                // iOS shows the line wherever Mornye is in the background.
                notification: android
                    ? settings.lockScreenLyricsInNotification
                    : null,
                widget: settings.lockScreenLyricsInWidget,
              ),
              _lockScreenRow(),
              SettingsReveal(
                visible: lockScreen,
                label: context.l10n.lyricsLockScreenPreference,
                child: _lockScreenPreference(context, ref, settings),
              ),
              SettingsReveal(visible: lockScreen, child: _keepTitleRow()),
              if (android)
                SettingsReveal(visible: lockScreen, child: _notificationRow()),
              SettingsReveal(visible: lockScreen, child: _widgetRow()),
            ],
          ),
        ),
    ];
  }

  List<Widget> _downloadSlivers() {
    final mode = settings.lyricsMode;
    final providerRows = _providerOptionRows();
    final target = settingsSearchTargetOf(context);
    return [
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            LyricsFilesPreview(
              embedded: savesLyrics && mode != 'external',
              separate: savesLyrics && mode != 'embed',
            ),
            _embedLyricsRow(),
            SettingsReveal(
              visible: savesLyrics,
              label: context.l10n.lyricsMode,
              child: _lyricsModeRow(),
            ),
            SettingsReveal(visible: savesLyrics, child: _providersRow()),
            SettingsReveal(visible: savesLyrics, child: _bestTimingRow()),
          ],
        ),
      ),
      // Provider options apply only while downloads save lyrics.
      SliverToBoxAdapter(
        child: SettingsReveal(
          visible:
              savesLyrics ||
              providerRows.any((row) => settingsRowLabel(row) == target),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSectionHeader(
                title: context.l10n.lyricsSectionFromProviders,
              ),
              SettingsGroup(connected: true, children: providerRows),
            ],
          ),
        ),
      ),
    ];
  }

  /// The text size slider without the sample line the view's drawing above
  /// it already shows at that size.
  Widget _phoneTextSizeRow() {
    final l10n = context.l10n;
    final scale = ref.watch(
      themeProvider.select((theme) => theme.lyricsTextScale),
    );
    final theme = ref.read(themeProvider.notifier);
    final percent = '${(scale * 100).round()}%';
    return SettingsSearchTarget(
      label: l10n.lyricsTextSize,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.tokens.rowPaddingH,
          vertical: 16,
        ),
        child: SliderHoldScope(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SliderValueHeader(
                title: l10n.lyricsTextSize,
                value: percent,
                trailing: AppIconButton(
                  tooltip: l10n.libraryFilterReset,
                  onPressed: scale == 1
                      ? null
                      : () => theme.setLyricsTextScale(1),
                  icon: const Icon(Icons.restart_alt),
                ),
              ),
              AppSlider(
                value: scale,
                min: 0.8,
                max: 1.4,
                divisions: 12,
                label: percent,
                semanticLabel: l10n.lyricsTextSize,
                semanticFormatterCallback: (value) =>
                    '${(value * 100).round()}%',
                onChanged: (value) =>
                    theme.setLyricsTextScale(value, persist: false),
                onChangeEnd: theme.setLyricsTextScale,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _timingRow() => SettingsSearchTarget(
    label: context.l10n.lyricsOffset,
    child: const LyricsOffsetSetting(),
  );

  Widget _keepScreenOnRow() => SettingsSwitchItem(
    icon: Icons.light_mode_outlined,
    title: context.l10n.lyricsKeepScreenOn,
    subtitle: _notes(
      context.l10n.lyricsKeepScreenOnShort,
      context.l10n.lyricsKeepScreenOnSubtitle,
    ),
    value: settings.keepScreenOnLyrics,
    onChanged: notifier.setKeepScreenOnLyrics,
  );

  Widget _lockScreenRow() => SettingsSwitchItem(
    icon: Icons.screen_lock_portrait_outlined,
    title: context.l10n.lyricsLockScreen,
    subtitle: ios
        ? _notes(
            context.l10n.lyricsLockScreenShortIos,
            context.l10n.lyricsLockScreenSubtitleIos,
          )
        : _notes(
            context.l10n.lyricsLockScreenShort,
            context.l10n.lyricsLockScreenSubtitle,
          ),
    value: settings.lockScreenLyrics,
    onChanged: notifier.setLockScreenLyrics,
  );

  /// [subtitle] with why a lock screen option is greyed, while it is.
  String _needsLockScreen(String subtitle) => _notes(subtitle, subtitle, [
    if (!settings.lockScreenLyrics)
      context.l10n.lyricsSettingNeedsSwitch(context.l10n.lyricsLockScreen),
  ]);

  Widget _keepTitleRow() => SettingsSwitchItem(
    key: const ValueKey('lock-screen-lyrics-keep-title'),
    icon: Icons.title_rounded,
    title: context.l10n.lyricsLockScreenKeepTitle,
    subtitle: _needsLockScreen(context.l10n.lyricsLockScreenKeepTitleSubtitle),
    value: settings.lockScreenLyricsKeepTitle,
    enabled: settings.lockScreenLyrics,
    onChanged: notifier.setLockScreenLyricsKeepTitle,
  );

  Widget _notificationRow() => SettingsSwitchItem(
    key: const ValueKey('lock-screen-lyrics-notification'),
    icon: Icons.notifications_outlined,
    title: context.l10n.lyricsLockScreenNotification,
    subtitle: _needsLockScreen(
      context.l10n.lyricsLockScreenNotificationSubtitle,
    ),
    value: settings.lockScreenLyricsInNotification,
    enabled: settings.lockScreenLyrics,
    onChanged: notifier.setLockScreenLyricsInNotification,
  );

  Widget _widgetRow() => SettingsSwitchItem(
    key: const ValueKey('lock-screen-lyrics-widget'),
    icon: Icons.widgets_outlined,
    title: context.l10n.lyricsLockScreenWidget,
    subtitle: _needsLockScreen(context.l10n.lyricsLockScreenWidgetSubtitle),
    value: settings.lockScreenLyricsInWidget,
    enabled: settings.lockScreenLyrics,
    onChanged: notifier.setLockScreenLyricsInWidget,
  );

  Widget _playerLineRow() => SettingsSwitchItem(
    key: const ValueKey('lyric-snippet-preview'),
    icon: Icons.lyrics_outlined,
    title: context.l10n.lyricsPlayerPreview,
    subtitle: _notes(
      context.l10n.lyricsPlayerPreviewShort,
      context.l10n.lyricsPlayerPreviewSubtitle,
    ),
    value: settings.playerShowLyricSnippet,
    onChanged: notifier.setPlayerShowLyricSnippet,
  );

  Widget _playerLineTranslationRow() => SettingsSwitchItem(
    key: const ValueKey('lyric-snippet-translation'),
    icon: Icons.translate_rounded,
    title: context.l10n.lyricsPlayerPreviewTranslation,
    subtitle: _notes(
      context.l10n.lyricsPlayerPreviewTranslationShort,
      context.l10n.lyricsPlayerPreviewTranslationSubtitle,
      [
        if (!settings.playerShowLyricSnippet)
          context.l10n.lyricsSettingNeedsSwitch(
            context.l10n.lyricsPlayerPreview,
          ),
      ],
    ),
    value: settings.playerLyricSnippetTranslation,
    enabled: settings.playerShowLyricSnippet,
    onChanged: notifier.setPlayerLyricSnippetTranslation,
  );

  Widget _romanizeRow() => SettingsSwitchItem(
    key: const ValueKey('lyrics-romanize'),
    icon: Icons.record_voice_over_outlined,
    title: context.l10n.lyricsRomanize,
    subtitle: _notes(
      context.l10n.lyricsRomanizeShort,
      context.l10n.lyricsRomanizeSubtitle,
    ),
    value: settings.lyricsRomanize,
    onChanged: notifier.setLyricsRomanize,
  );

  Widget _romanizedMainLineRow() => SettingsSwitchItem(
    key: const ValueKey('lyrics-romanized-main-line'),
    icon: Icons.swap_vert_rounded,
    title: context.l10n.lyricsRomanizedMainLine,
    subtitle: _notes(
      context.l10n.lyricsRomanizedMainLineShort,
      context.l10n.lyricsRomanizedMainLineSubtitle,
    ),
    value: settings.lyricsRomanizedMainLine,
    onChanged: notifier.setLyricsRomanizedMainLine,
  );

  Widget _aiTranslationRow() => SettingsItem(
    key: const ValueKey('lyrics-ai-translation'),
    icon: Icons.auto_awesome_outlined,
    title: context.l10n.lyricsAiTranslation,
    subtitle: aiReady
        ? lyricsAiProviderName(context.l10n, aiProvider)
        : context.l10n.lyricsAiTranslationOff,
    onTap: () =>
        pushPage<void>(context, (_) => const LyricsAiTranslationPage()),
  );

  Widget _embedLyricsRow() {
    final l10n = context.l10n;
    return SettingsSwitchItem(
      icon: Icons.subtitles_outlined,
      title: l10n.optionsEmbedLyrics,
      subtitle: settings.embedMetadata
          ? l10n.optionsEmbedLyricsSubtitle
          // Material names the switch and the page that hold it back.
          : _phone
          ? l10n.lyricsEmbedNeedsMetadata(
              l10n.optionsEmbedMetadata,
              l10n.settingsMetadata,
            )
          : l10n.downloadEmbedLyricsDisabled,
      value: settings.embedLyrics,
      enabled: settings.embedMetadata,
      onChanged: notifier.setEmbedLyrics,
      showDivider: savesLyrics,
    );
  }

  Widget _lyricsModeRow() => SettingsChoiceItem<String>(
    icon: Icons.lyrics_outlined,
    title: context.l10n.lyricsMode,
    description: context.l10n.lyricsModeDescription,
    subtitle: _getLyricsModeLabel(context, settings.lyricsMode),
    selected: settings.lyricsMode,
    choices: _lyricsModeChoices(context),
    onSelected: notifier.setLyricsMode,
  );

  Widget _providersRow() => SettingsItem(
    icon: Icons.source_outlined,
    title: context.l10n.lyricsProvidersTitle,
    subtitle: _getLyricsProvidersSubtitle(
      context,
      settings.lyricsProviders,
      <String, String>{
        for (final extension in ref.watch(extensionProvider).extensions)
          'extension:${extension.id.toLowerCase()}': extension.displayName,
      },
    ),
    onTap: () =>
        pushPage<void>(context, (_) => const LyricsProviderPriorityPage()),
  );

  Widget _bestTimingRow() => SettingsSwitchItem(
    key: const ValueKey('lyrics-prefer-best-timing'),
    icon: Icons.timer_outlined,
    title: context.l10n.lyricsPreferBestTiming,
    subtitle: settings.lyricsPreferBestTiming
        ? _notes(
            context.l10n.lyricsPreferBestTimingEnabledShort,
            context.l10n.lyricsPreferBestTimingEnabled,
          )
        : _notes(
            context.l10n.lyricsPreferBestTimingDisabledShort,
            context.l10n.lyricsPreferBestTimingDisabled,
          ),
    value: settings.lyricsPreferBestTiming,
    onChanged: notifier.setLyricsPreferBestTiming,
    showDivider: false,
  );

  List<Widget> _providerOptionRows() {
    final l10n = context.l10n;
    return [
      SettingsSwitchItem(
        key: const ValueKey('lyrics-option-netease-translation'),
        icon: Icons.translate_outlined,
        title: l10n.downloadNeteaseIncludeTranslation,
        subtitle: settings.lyricsIncludeTranslationNetease
            ? l10n.downloadNeteaseIncludeTranslationEnabled
            : l10n.downloadNeteaseIncludeTranslationDisabled,
        value: settings.lyricsIncludeTranslationNetease,
        onChanged: notifier.setLyricsIncludeTranslationNetease,
      ),
      SettingsSwitchItem(
        key: const ValueKey('lyrics-option-netease-romanization'),
        icon: Icons.text_fields_outlined,
        title: l10n.downloadNeteaseIncludeRomanization,
        subtitle: settings.lyricsIncludeRomanizationNetease
            ? l10n.downloadNeteaseIncludeRomanizationEnabled
            : l10n.downloadNeteaseIncludeRomanizationDisabled,
        value: settings.lyricsIncludeRomanizationNetease,
        onChanged: notifier.setLyricsIncludeRomanizationNetease,
      ),
      SettingsSwitchItem(
        key: const ValueKey('lyrics-option-multi-person'),
        icon: Icons.record_voice_over_outlined,
        title: l10n.downloadAppleQqMultiPerson,
        subtitle: settings.lyricsMultiPersonWordByWord
            ? l10n.downloadAppleQqMultiPersonEnabled
            : l10n.downloadAppleQqMultiPersonDisabled,
        value: settings.lyricsMultiPersonWordByWord,
        onChanged: notifier.setLyricsMultiPersonWordByWord,
      ),
      SettingsSwitchItem(
        key: const ValueKey('lyrics-option-elrc-word-sync'),
        icon: Icons.graphic_eq_outlined,
        title: l10n.downloadAppleElrcWordSync,
        subtitle: settings.lyricsAppleElrcWordSync
            ? l10n.downloadAppleElrcWordSyncEnabled
            : l10n.downloadAppleElrcWordSyncDisabled,
        value: settings.lyricsAppleElrcWordSync,
        onChanged: notifier.setLyricsAppleElrcWordSync,
      ),
      SettingsItem(
        key: const ValueKey('lyrics-option-musixmatch-language'),
        icon: Icons.language_outlined,
        title: l10n.downloadMusixmatchLanguage,
        subtitle: settings.musixmatchLanguage.isEmpty
            ? l10n.downloadMusixmatchLanguageAuto
            : settings.musixmatchLanguage.toUpperCase(),
        onTap: () => _showMusixmatchLanguagePicker(
          context,
          ref,
          settings.musixmatchLanguage,
        ),
        showDivider: false,
      ),
    ];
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
