import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/screens/settings/metadata_provider_priority_page.dart';
import 'package:mornye/screens/settings/metadata_separator_settings_page.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';

class MetadataSettingsPage extends ConsumerWidget {
  const MetadataSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    return PopScope(
      canPop: true,
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.settingsMetadata),

            ...settingsSectionSlivers(
              title: context.l10n.sectionDownload,
              children: [
                SettingsSwitchItem(
                  icon: Icons.sell_outlined,
                  title: context.l10n.optionsEmbedMetadata,
                  subtitle: settings.embedMetadata
                      ? context.l10n.optionsEmbedMetadataSubtitleOn
                      : context.l10n.optionsEmbedMetadataSubtitleOff,
                  value: settings.embedMetadata,
                  onChanged: (v) =>
                      ref.read(settingsProvider.notifier).setEmbedMetadata(v),
                  showDivider: settings.embedMetadata,
                ),
                if (settings.embedMetadata) ...[
                  SettingsChoiceItem<String>(
                    icon: Icons.people_alt_outlined,
                    title: context.l10n.optionsArtistTagMode,
                    description: context.l10n.optionsArtistTagModeDescription,
                    subtitle: _getArtistTagModeLabel(
                      context,
                      settings.artistTagMode,
                    ),
                    selected: settings.artistTagMode,
                    choices: _artistTagModeChoices(context),
                    onSelected: ref
                        .read(settingsProvider.notifier)
                        .setArtistTagMode,
                  ),
                  SettingsItem(
                    icon: Icons.format_list_bulleted,
                    title: context.l10n.metadataSeparators,
                    onTap: () => pushPage<void>(
                      context,
                      (_) => const MetadataSeparatorSettingsPage(),
                    ),
                  ),
                  SettingsChoiceItem<int>(
                    icon: Icons.photo_size_select_large_outlined,
                    title: context.l10n.optionsEmbeddedCoverSize,
                    description:
                        context.l10n.optionsEmbeddedCoverSizeDescription,
                    subtitle: _getEmbeddedCoverSizeLabel(
                      context,
                      settings.embeddedCoverMaxDimension,
                    ),
                    selected: settings.embeddedCoverMaxDimension,
                    choices: [
                      for (final maxDimension in const [
                        0,
                        500,
                        1000,
                        1500,
                        2000,
                      ])
                        AppChoice(
                          maxDimension,
                          maxDimension == 0
                              ? Icons.image_outlined
                              : Icons.compress_outlined,
                          _getEmbeddedCoverSizeLabel(context, maxDimension),
                        ),
                    ],
                    onSelected: ref
                        .read(settingsProvider.notifier)
                        .setEmbeddedCoverMaxDimension,
                  ),
                  SettingsSwitchItem(
                    icon: Icons.graphic_eq,
                    title: context.l10n.optionsReplayGain,
                    subtitle: settings.embedReplayGain
                        ? context.l10n.optionsReplayGainSubtitleOn
                        : context.l10n.optionsReplayGainSubtitleOff,
                    value: settings.embedReplayGain,
                    onChanged: (v) => ref
                        .read(settingsProvider.notifier)
                        .setEmbedReplayGain(v),
                    showDivider: false,
                  ),
                ],
              ],
            ),

            if (settings.embedMetadata)
              ...settingsSectionSlivers(
                title: context.l10n.downloadMetadataTags,
                children: [
                  for (final (key, title, icon) in [
                    (
                      'comment',
                      context.l10n.editMetadataFieldComment,
                      Icons.comment_outlined,
                    ),
                    (
                      'genre',
                      context.l10n.editMetadataFieldGenre,
                      Icons.category_outlined,
                    ),
                    (
                      'composer',
                      context.l10n.editMetadataFieldComposer,
                      Icons.person_outline,
                    ),
                    (
                      'label',
                      context.l10n.editMetadataFieldLabel,
                      Icons.label_outline,
                    ),
                    (
                      'copyright',
                      context.l10n.editMetadataFieldCopyright,
                      Icons.copyright,
                    ),
                    ('isrc', context.l10n.editMetadataFieldIsrc, Icons.tag),
                    ('upc', context.l10n.editMetadataFieldUpc, Icons.qr_code),
                  ])
                    SettingsSwitchItem(
                      icon: icon,
                      title: title,
                      value: !settings.excludedDownloadTags.contains(key),
                      onChanged: (enabled) => ref
                          .read(settingsProvider.notifier)
                          .setDownloadTag(key, enabled),
                      showDivider: key != 'upc',
                    ),
                ],
              ),

            ...settingsSectionSlivers(
              title: context.l10n.sectionMetadataProviders,
              children: [
                SettingsItem(
                  icon: Icons.source_outlined,
                  title: context.l10n.metadataProvidersTitle,
                  subtitle: context.l10n.metadataProvidersSubtitle,
                  onTap: () => pushPage<void>(
                    context,
                    (_) => const MetadataProviderPriorityPage(),
                  ),
                  showDivider: false,
                ),
              ],
            ),

            ...settingsSectionSlivers(
              title: context.l10n.sectionDuplicates,
              children: [
                SettingsSwitchItem(
                  icon: Icons.filter_list_outlined,
                  title: context.l10n.downloadDeduplication,
                  subtitle: settings.deduplicateDownloads
                      ? settings.allowQualityVariants
                            ? context
                                  .l10n
                                  .downloadDeduplicationWithQualityVariants
                            : context.l10n.downloadDeduplicationEnabled
                      : context.l10n.downloadDeduplicationDisabled,
                  value: settings.deduplicateDownloads,
                  onChanged: (value) => ref
                      .read(settingsProvider.notifier)
                      .setDeduplicateDownloads(value),
                ),
                SettingsSwitchItem(
                  icon: Icons.library_music_outlined,
                  title: context.l10n.downloadQualityVariants,
                  subtitle: context.l10n.downloadQualityVariantsDescription,
                  value: settings.allowQualityVariants,
                  onChanged: (value) => ref
                      .read(settingsProvider.notifier)
                      .setAllowQualityVariants(value),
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

  String _getArtistTagModeLabel(BuildContext context, String mode) {
    switch (mode) {
      case artistTagModeSplitVorbis:
        return context.l10n.optionsArtistTagModeSplitVorbis;
      case artistTagModePrimary:
        return context.l10n.optionsArtistTagModePrimary;
      default:
        return context.l10n.optionsArtistTagModeJoined;
    }
  }

  String _getEmbeddedCoverSizeLabel(BuildContext context, int maxDimension) {
    if (maxDimension <= 0) {
      return context.l10n.optionsEmbeddedCoverSizeOriginal;
    }
    return '$maxDimension × $maxDimension px';
  }

  List<AppChoice<String>> _artistTagModeChoices(BuildContext context) => [
    AppChoice(
      artistTagModeJoined,
      Icons.segment_outlined,
      context.l10n.optionsArtistTagModeJoined,
      subtitle: context.l10n.optionsArtistTagModeJoinedSubtitle,
    ),
    AppChoice(
      artistTagModeSplitVorbis,
      Icons.library_music_outlined,
      context.l10n.optionsArtistTagModeSplitVorbis,
      subtitle: context.l10n.optionsArtistTagModeSplitVorbisSubtitle,
    ),
    AppChoice(
      artistTagModePrimary,
      Icons.person_outline,
      context.l10n.optionsArtistTagModePrimary,
      subtitle: context.l10n.optionsArtistTagModePrimarySubtitle,
    ),
  ];
}
