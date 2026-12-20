import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart' show AppSettings;
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/screens/settings/metadata_provider_priority_page.dart';
import 'package:mornye/screens/settings/metadata_separator_settings_page.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_download.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';

class MetadataSettingsPage extends ConsumerWidget {
  const MetadataSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = _MetadataRows(context, ref, ref.watch(settingsProvider));

    return PopScope(
      canPop: true,
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.settingsMetadata),
            // Material leads with a drawing of the file's tags at every size.
            if (materialRefreshedLayout(context))
              ..._phoneSlivers(context, rows)
            else
              ..._allSlivers(context, rows),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// The page as Mornye and a television show it.
  List<Widget> _allSlivers(BuildContext context, _MetadataRows rows) {
    final embed = rows.settings.embedMetadata;
    return [
      ...settingsSectionSlivers(
        title: context.l10n.sectionDownload,
        children: [
          rows.embed(),
          if (embed) ...[
            rows.artistTagMode(),
            rows.separators(),
            rows.coverSize(),
            rows.replayGain(),
          ],
        ],
      ),

      if (embed)
        ...settingsSectionSlivers(
          title: context.l10n.downloadMetadataTags,
          children: [
            for (final tag in _downloadTags(context)) rows.downloadTag(tag),
          ],
        ),

      ..._providerAndDuplicateSlivers(context, rows),
    ];
  }

  List<Widget> _providerAndDuplicateSlivers(
    BuildContext context,
    _MetadataRows rows,
  ) => [
    ...settingsSectionSlivers(
      title: context.l10n.sectionMetadataProviders,
      children: [rows.providers()],
    ),

    ...settingsSectionSlivers(
      title: context.l10n.sectionDuplicates,
      children: [rows.deduplicate(), rows.qualityVariants()],
    ),
  ];

  /// Material's page: everything hangs on Embed Metadata, so its tag card
  /// comes first and the tag switches follow while tags are written.
  List<Widget> _phoneSlivers(BuildContext context, _MetadataRows rows) {
    final l10n = context.l10n;
    final settings = rows.settings;
    final embed = settings.embedMetadata;
    final tags = _downloadTags(context);
    final first = '${l10n.trackArtist} A';
    final second = '${l10n.trackArtist} B';
    final target = settingsSearchTargetOf(context);
    final artistSearched =
        target == l10n.optionsArtistTagMode ||
        target == l10n.metadataSeparators;
    return [
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: l10n.sectionDownload),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            SettingsPreviewRow(
              height: MetadataTagPreview.height,
              child: MetadataTagPreview(
                embed: embed,
                coverDimension: settings.embeddedCoverMaxDimension,
                coverLabel: settings.embeddedCoverMaxDimension > 0
                    ? _getEmbeddedCoverSizeLabel(
                        context,
                        settings.embeddedCoverMaxDimension,
                      )
                    : l10n.trackConvertOriginal,
                tags: [
                  for (final tag in tags)
                    (
                      key: tag.key,
                      label: tag.title,
                      on: !settings.excludedDownloadTags.contains(tag.key),
                    ),
                  (
                    key: 'replaygain',
                    label: l10n.optionsReplayGain,
                    on: settings.embedReplayGain,
                  ),
                ],
              ),
            ),
            rows.embed(),
            SettingsReveal(
              visible: embed,
              label: l10n.optionsEmbeddedCoverSize,
              child: rows.coverSize(),
            ),
            SettingsReveal(visible: embed, child: rows.replayGain()),
          ],
        ),
      ),
      // One reveal for the whole group keeps its drawing first, so a wide
      // page sets it beside the rows; a search for either row shows it.
      SliverToBoxAdapter(
        child: SettingsReveal(
          visible: embed || artistSearched,
          child: SettingsRevealGroup(
            children: [
              SettingsPreviewRow(
                height: ArtistTagPreview.height,
                child: ArtistTagPreview(
                  first: first,
                  second: second,
                  values: artistTagPreviewValues(
                    '$first, $second',
                    settings.artistTagMode,
                    settings.metadataSeparators.artist,
                  ),
                ),
              ),
              rows.artistTagMode(),
              rows.separators(),
            ],
          ),
        ),
      ),
      // The tag switches mean nothing while no tags are written.
      SliverToBoxAdapter(
        child: SettingsReveal(
          visible: embed,
          label: l10n.downloadMetadataTags,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSectionHeader(title: l10n.downloadMetadataTags),
              SettingsGroup(
                connected: true,
                children: [
                  for (final tag in tags)
                    tag.key == tags.first.key
                        // A search for the Tags heading lands on its first row.
                        ? SettingsSearchTarget(
                            key: ValueKey(tag.key),
                            label: l10n.downloadMetadataTags,
                            child: rows.downloadTag(tag),
                          )
                        : KeyedSubtree(
                            key: ValueKey(tag.key),
                            child: rows.downloadTag(tag),
                          ),
                ],
              ),
            ],
          ),
        ),
      ),
      ..._providerAndDuplicateSlivers(context, rows),
    ];
  }

  /// The optional tags a download writes, each with its own switch.
  List<({String key, String title, IconData icon})> _downloadTags(
    BuildContext context,
  ) => [
    (
      key: 'comment',
      title: context.l10n.editMetadataFieldComment,
      icon: Icons.comment_outlined,
    ),
    (
      key: 'genre',
      title: context.l10n.editMetadataFieldGenre,
      icon: Icons.category_outlined,
    ),
    (
      key: 'composer',
      title: context.l10n.editMetadataFieldComposer,
      icon: Icons.person_outline,
    ),
    (
      key: 'label',
      title: context.l10n.editMetadataFieldLabel,
      icon: Icons.label_outline,
    ),
    (
      key: 'copyright',
      title: context.l10n.editMetadataFieldCopyright,
      icon: Icons.copyright,
    ),
    (key: 'isrc', title: context.l10n.editMetadataFieldIsrc, icon: Icons.tag),
    (key: 'upc', title: context.l10n.editMetadataFieldUpc, icon: Icons.qr_code),
  ];
}

/// The Metadata page's rows, the same on every layout.
class _MetadataRows {
  _MetadataRows(this.context, this.ref, this.settings);

  final BuildContext context;
  final WidgetRef ref;
  final AppSettings settings;

  SettingsNotifier get _notifier => ref.read(settingsProvider.notifier);

  Widget embed() => SettingsSwitchItem(
    icon: Icons.sell_outlined,
    title: context.l10n.optionsEmbedMetadata,
    subtitle: settings.embedMetadata
        ? context.l10n.optionsEmbedMetadataSubtitleOn
        : context.l10n.optionsEmbedMetadataSubtitleOff,
    value: settings.embedMetadata,
    onChanged: (v) => _notifier.setEmbedMetadata(v),
    showDivider: settings.embedMetadata,
  );

  Widget artistTagMode() => SettingsChoiceItem<String>(
    icon: Icons.people_alt_outlined,
    title: context.l10n.optionsArtistTagMode,
    description: context.l10n.optionsArtistTagModeDescription,
    subtitle: _getArtistTagModeLabel(context, settings.artistTagMode),
    selected: settings.artistTagMode,
    choices: _artistTagModeChoices(context),
    onSelected: _notifier.setArtistTagMode,
  );

  Widget separators() => SettingsItem(
    icon: Icons.format_list_bulleted,
    title: context.l10n.metadataSeparators,
    onTap: () =>
        pushPage<void>(context, (_) => const MetadataSeparatorSettingsPage()),
  );

  Widget coverSize() => SettingsChoiceItem<int>(
    icon: Icons.photo_size_select_large_outlined,
    title: context.l10n.optionsEmbeddedCoverSize,
    description: context.l10n.optionsEmbeddedCoverSizeDescription,
    subtitle: _getEmbeddedCoverSizeLabel(
      context,
      settings.embeddedCoverMaxDimension,
    ),
    selected: settings.embeddedCoverMaxDimension,
    choices: [
      for (final maxDimension in const [0, 500, 1000, 1500, 2000])
        AppChoice(
          maxDimension,
          maxDimension == 0 ? Icons.image_outlined : Icons.compress_outlined,
          _getEmbeddedCoverSizeLabel(context, maxDimension),
        ),
    ],
    onSelected: _notifier.setEmbeddedCoverMaxDimension,
  );

  Widget replayGain() => SettingsSwitchItem(
    icon: Icons.graphic_eq,
    title: context.l10n.optionsReplayGain,
    subtitle: settings.embedReplayGain
        ? context.l10n.optionsReplayGainSubtitleOn
        : context.l10n.optionsReplayGainSubtitleOff,
    value: settings.embedReplayGain,
    onChanged: (v) => _notifier.setEmbedReplayGain(v),
    showDivider: false,
  );

  Widget downloadTag(({String key, String title, IconData icon}) tag) =>
      SettingsSwitchItem(
        icon: tag.icon,
        title: tag.title,
        value: !settings.excludedDownloadTags.contains(tag.key),
        onChanged: (enabled) => _notifier.setDownloadTag(tag.key, enabled),
        showDivider: tag.key != 'upc',
      );

  Widget providers() => SettingsItem(
    icon: Icons.source_outlined,
    title: context.l10n.metadataProvidersTitle,
    subtitle: context.l10n.metadataProvidersSubtitle,
    onTap: () =>
        pushPage<void>(context, (_) => const MetadataProviderPriorityPage()),
    showDivider: false,
  );

  Widget deduplicate() => SettingsSwitchItem(
    icon: Icons.filter_list_outlined,
    title: context.l10n.downloadDeduplication,
    subtitle: settings.deduplicateDownloads
        ? settings.allowQualityVariants
              ? context.l10n.downloadDeduplicationWithQualityVariants
              : context.l10n.downloadDeduplicationEnabled
        : context.l10n.downloadDeduplicationDisabled,
    value: settings.deduplicateDownloads,
    onChanged: (value) => _notifier.setDeduplicateDownloads(value),
  );

  Widget qualityVariants() => SettingsSwitchItem(
    icon: Icons.library_music_outlined,
    title: context.l10n.downloadQualityVariants,
    subtitle: context.l10n.downloadQualityVariantsDescription,
    value: settings.allowQualityVariants,
    onChanged: (value) => _notifier.setAllowQualityVariants(value),
    showDivider: false,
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
