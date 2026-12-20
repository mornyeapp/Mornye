import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart' show AppSettings;
import 'package:mornye/utils/audio_conversion_utils.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/screens/settings/download_fallback_extensions_page.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart' show MornyeSettingsTheme;
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/dither_type_choice.dart';
import 'package:mornye/widgets/download_service_picker.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_download.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_search_field.dart';

part 'download_settings_page_widgets.dart';

/// A part of the Download page that a phone shows as a page of its own;
/// [network] also holds what happens when a download fails.
enum DownloadSettingsSection { converting, network }

/// The phone part holding the row a Settings search result names by
/// [label], or null for a row on the Download list itself.
DownloadSettingsSection? downloadSectionFor(
  AppLocalizations l10n,
  String label,
) {
  const converting = DownloadSettingsSection.converting;
  const network = DownloadSettingsSection.network;
  return <String, DownloadSettingsSection>{
    l10n.downloadAutoConvert: converting,
    l10n.downloadAutoConvertFormat: converting,
    l10n.downloadAutoConvertMaxBitDepth: converting,
    l10n.downloadAutoConvertMaxSampleRate: converting,
    l10n.downloadAutoConvertSmartDither: converting,
    l10n.trackConvertDitherSmartType: converting,
    l10n.downloadAutoConvertBitrate: converting,
    l10n.downloadRedownloadFakeHiRes: converting,
    l10n.settingsDownloadNetwork: network,
    l10n.settingsConcurrentDownloads: network,
    l10n.downloadNativeWorker: network,
    l10n.downloadNetworkCompatibilityMode: network,
    l10n.downloadAllowLocalNetwork: network,
    l10n.downloadSongLinkRegion: network,
    l10n.downloadPartNetwork: network,
    l10n.optionsAutoFallback: network,
    l10n.downloadFallbackExtensions: network,
    l10n.settingsAutoExportFailed: network,
    l10n.downloadPartFallback: network,
  }[label];
}

class DownloadSettingsPage extends ConsumerStatefulWidget {
  const DownloadSettingsPage({super.key, this.section});

  /// The part the refreshed Material layout shows; null shows the service,
  /// the quality and the list of parts. Mornye and TV keep one page.
  final DownloadSettingsSection? section;

  @override
  ConsumerState<DownloadSettingsPage> createState() =>
      _DownloadSettingsPageState();
}

class _DownloadSettingsPageState extends ConsumerState<DownloadSettingsPage> {
  /// The part a Settings search result lives in on a phone, which this page
  /// then shows in place of the list.
  DownloadSettingsSection? _searchSection;
  bool _searchResolved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_searchResolved) return;
    _searchResolved = true;
    final target = settingsSearchTargetOf(context);
    if (widget.section == null && target != null) {
      _searchSection = downloadSectionFor(context.l10n, target);
    }
  }

  /// The settings and extensions of the current build. Rows read them, and
  /// so do their callbacks, which run outside build.
  late AppSettings _settings;
  late ExtensionState _extensionState;
  AppSettings get settings => _settings;
  SettingsNotifier get _notifier => ref.read(settingsProvider.notifier);
  bool get hasDownloadExtensions => _extensionState.extensions.any(
    (extension) => extension.enabled && extension.hasDownloadProvider,
  );
  List<QualityOption> get qualityOptions {
    final selectedDownloadService = resolveEffectiveDownloadService(
      settings.defaultService,
      _extensionState,
    );
    final selectedDownloadExtension = _extensionState.extensions
        .where(
          (extension) =>
              extension.enabled &&
              extension.hasDownloadProvider &&
              extension.id == selectedDownloadService,
        )
        .firstOrNull;
    return selectedDownloadExtension?.qualityOptions ?? const <QualityOption>[];
  }

  bool get canSelectQuality => qualityOptions.isNotEmpty;
  bool get nativeWorkerAvailable => Platform.isAndroid && hasDownloadExtensions;
  bool get losslessTarget =>
      isLosslessAutoConvertFormat(settings.autoConvertFormat);

  @override
  Widget build(BuildContext context) {
    _settings = ref.watch(settingsProvider);
    _extensionState = ref.watch(extensionProvider);
    // Material splits the page into the everyday choices and a few parts.
    final phone = materialRefreshedLayout(context);
    final section = phone ? widget.section ?? _searchSection : null;

    return PopScope(
      canPop: true,
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(
              title: section == null
                  ? context.l10n.settingsDownload
                  : _sectionTitle(section),
            ),
            if (!phone)
              ..._allSlivers()
            else if (section == null)
              ..._landingSlivers()
            else
              ..._sectionSlivers(section),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  /// Every part in one list, as in Mornye and on a TV.
  List<Widget> _allSlivers() => [
    ...settingsSectionSlivers(
      title: context.l10n.sectionService,
      connected: true,
      children: [_serviceRow()],
    ),

    ...settingsSectionSlivers(
      title: context.l10n.sectionAudioQuality,
      connected: true,
      children: [
        _askRow(),
        if (!settings.askQualityBeforeDownload && canSelectQuality)
          for (final quality in qualityOptions) _qualityRow(quality),
        _fakeHiResRow(),
        _findsHiddenConvertRows(_autoConvertRow()),
        if (settings.autoConvertDownloads) ...[
          _convertFormatRow(),
          if (losslessTarget) ...[
            _bitDepthRow(),
            _sampleRateRow(),
            _smartDitherRow(),
            _ditherTypeRow(),
          ] else
            _bitrateRow(),
        ],
      ],
    ),

    ...settingsSectionSlivers(
      title: context.l10n.sectionPerformance,
      children: [
        _networkRow(),
        _concurrentRow(),
        if (Platform.isAndroid) _nativeWorkerRow(),
        _compatibilityRow(),
        _localNetworkRow(),
      ],
    ),

    ...settingsSectionSlivers(
      title: context.l10n.sectionSearchSource,
      connected: true,
      children: [
        const _MetadataSourceSelector(),
        const _DefaultSearchTabSelector(),
        _autoFallbackRow(),
        _fallbackExtensionsRow(),
      ],
    ),

    ...settingsSectionSlivers(
      title: context.l10n.sectionDownload,
      children: [_regionRow(), _autoExportRow()],
    ),
  ];

  /// The conversion rows this layout leaves out now; a search for one of
  /// them lands on the Auto-convert switch that brings it.
  Widget _findsHiddenConvertRows(Widget row) {
    final l10n = context.l10n;
    final on = settings.autoConvertDownloads;
    final hidden = [
      if (!on) l10n.downloadAutoConvertFormat,
      if (!on || !losslessTarget) ...[
        l10n.downloadAutoConvertMaxBitDepth,
        l10n.downloadAutoConvertMaxSampleRate,
        l10n.downloadAutoConvertSmartDither,
        l10n.trackConvertDitherSmartType,
      ],
      if (!on || losslessTarget) l10n.downloadAutoConvertBitrate,
    ];
    return hidden.fold(
      row,
      (child, label) => SettingsSearchTarget(label: label, child: child),
    );
  }

  IconData _sectionIcon(DownloadSettingsSection section) => switch (section) {
    DownloadSettingsSection.converting => Icons.auto_fix_high_outlined,
    DownloadSettingsSection.network => Icons.wifi,
  };

  String _sectionTitle(DownloadSettingsSection section) {
    final l10n = context.l10n;
    return switch (section) {
      DownloadSettingsSection.converting => l10n.downloadPartConverting,
      DownloadSettingsSection.network => l10n.downloadPartNetworkFailures,
    };
  }

  String _sectionHint(DownloadSettingsSection section) {
    final l10n = context.l10n;
    return switch (section) {
      DownloadSettingsSection.converting => l10n.downloadPartConvertingHint,
      DownloadSettingsSection.network => l10n.downloadPartNetworkFailuresHint,
    };
  }

  void _openSection(DownloadSettingsSection section) => pushPage<void>(
    context,
    (_) => MornyeSettingsTheme(child: DownloadSettingsPage(section: section)),
  );

  /// A phone's first page: the service, the quality, the search source and
  /// the parts.
  List<Widget> _landingSlivers() {
    final options = qualityOptions;
    final ask = settings.askQualityBeforeDownload;
    return [
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: context.l10n.sectionService),
      ),
      SliverToBoxAdapter(
        child: SettingsGroup(connected: true, children: [_serviceRow()]),
      ),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: context.l10n.sectionAudioQuality),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            _askRow(),
            for (final quality in options)
              SettingsReveal(
                key: ValueKey('quality:${quality.id}'),
                visible: !ask,
                child: _qualityRow(quality),
              ),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: context.l10n.sectionSearchSource),
      ),
      const SliverToBoxAdapter(
        child: SettingsGroup(
          connected: true,
          children: [_MetadataSourceSelector(), _DefaultSearchTabSelector()],
        ),
      ),
      // A section's worth of space, so the parts do not read as search rows.
      SliverPadding(
        padding: const EdgeInsets.only(top: 16),
        sliver: SliverToBoxAdapter(
          child: SettingsGroup(
            connected: true,
            children: [
              for (final section in DownloadSettingsSection.values)
                SettingsCategoryRow(
                  icon: _sectionIcon(section),
                  title: _sectionTitle(section),
                  description: _sectionHint(section),
                  onTap: () => _openSection(section),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _sectionSlivers(DownloadSettingsSection section) =>
      switch (section) {
        DownloadSettingsSection.converting => _convertingSlivers(),
        DownloadSettingsSection.network => _networkSlivers(),
      };

  List<Widget> _convertingSlivers() {
    final l10n = context.l10n;
    final on = settings.autoConvertDownloads;
    final lossless = losslessTarget;
    return [
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            SettingsPreviewRow(
              height: AutoConvertPreview.height,
              child: AutoConvertPreview(
                on: on,
                source: autoConvertPreviewSource(),
                target: autoConvertPreviewTarget(
                  l10n,
                  format: settings.autoConvertFormat,
                  bitrate: settings.autoConvertBitrate,
                  maxBitDepth: settings.autoConvertMaxBitDepth,
                  maxSampleRate: settings.autoConvertMaxSampleRate,
                  smartDither: settings.autoConvertSmartDither,
                  highPass: settings.autoConvertSmartDitherHighPass,
                ),
              ),
            ),
            _autoConvertRow(),
            SettingsReveal(
              visible: on,
              label: l10n.downloadAutoConvertFormat,
              child: _convertFormatRow(),
            ),
            SettingsReveal(
              visible: on && lossless,
              label: l10n.downloadAutoConvertMaxBitDepth,
              child: _bitDepthRow(),
            ),
            SettingsReveal(
              visible: on && lossless,
              label: l10n.downloadAutoConvertMaxSampleRate,
              child: _sampleRateRow(),
            ),
            SettingsReveal(visible: on && lossless, child: _smartDitherRow()),
            SettingsReveal(
              visible: on && lossless && settings.autoConvertSmartDither,
              label: l10n.trackConvertDitherSmartType,
              child: _ditherTypeRow(),
            ),
            SettingsReveal(
              visible: on && !lossless,
              label: l10n.downloadAutoConvertBitrate,
              child: _bitrateRow(),
            ),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            SettingsPreviewRow(
              height: FakeHiResPreview.height,
              child: FakeHiResPreview(on: settings.redownloadFakeHiRes),
            ),
            _fakeHiResRow(),
          ],
        ),
      ),
    ];
  }

  /// How downloads use the network and what happens when one fails, under
  /// their own labels, with the rare fixes of both last.
  List<Widget> _networkSlivers() {
    final order = _fallbackOrder();
    // A wide page sets each drawing beside its own rows, so each leads a
    // group of its own there.
    final wide = materialWideLayout(context);
    final network = [
      SettingsPreviewRow(
        height: DownloadNetworkPreview.height,
        child: DownloadNetworkPreview(
          wifiOnly: settings.downloadNetworkMode == 'wifi_only',
        ),
      ),
      _networkRow(),
    ];
    final concurrent = [
      SettingsPreviewRow(
        height: ConcurrentDownloadsPreview.height,
        child: ConcurrentDownloadsPreview(count: settings.concurrentDownloads),
      ),
      _concurrentRow(),
    ];
    final orderDrawing = SettingsPreviewRow(
      height: FallbackOrderPreview.heightFor(order.length),
      child: FallbackOrderPreview(names: order, on: settings.autoFallback),
    );
    return [
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: context.l10n.downloadPartNetwork),
      ),
      if (wide) ...[
        SliverToBoxAdapter(child: SettingsRevealGroup(children: network)),
        SliverToBoxAdapter(child: SettingsRevealGroup(children: concurrent)),
      ] else
        SliverToBoxAdapter(
          child: SettingsRevealGroup(children: [...network, ...concurrent]),
        ),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: context.l10n.downloadPartFallback),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            // One service alone has no order to show. Beside the rows the
            // drawing must lead the group unwrapped; keys hold the rest.
            if (!wide)
              SettingsReveal(visible: order.length > 1, child: orderDrawing)
            else if (order.length > 1)
              orderDrawing,
            KeyedSubtree(
              key: const ValueKey('auto-fallback'),
              child: _autoFallbackRow(),
            ),
            SettingsReveal(
              key: const ValueKey('fallback-extensions'),
              visible: settings.autoFallback,
              child: _fallbackExtensionsRow(),
            ),
            KeyedSubtree(
              key: const ValueKey('auto-export'),
              child: _autoExportRow(),
            ),
          ],
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(
          title: context.l10n.settingsTroubleshooting,
        ),
      ),
      SliverToBoxAdapter(
        child: SettingsGroup(
          connected: true,
          children: [
            if (Platform.isAndroid) _nativeWorkerRow(),
            _compatibilityRow(),
            _localNetworkRow(),
            _regionRow(),
          ],
        ),
      ),
    ];
  }

  /// The services a download tries in order: the chosen one, then every
  /// other one Fallback Extensions allows, by download priority.
  List<String> _fallbackOrder() {
    final allowed = settings.downloadFallbackExtensionIds;
    return fallbackOrderNames(
      [
        for (final extension in _extensionState.downloadProviders())
          (id: extension.id, name: extension.displayName),
      ],
      resolveEffectiveDownloadService(settings.defaultService, _extensionState),
      (id) => allowed == null || allowed.contains(id),
    );
  }

  Widget _serviceRow() => _ServiceSelector(
    currentService: settings.defaultService,
    onChanged: (service) => _notifier.setDefaultService(service),
  );

  Widget _askRow() => SettingsSwitchItem(
    icon: Icons.tune,
    title: context.l10n.downloadAskBeforeDownload,
    subtitle: !hasDownloadExtensions
        ? context.l10n.extensionsNoDownloadProvider
        : canSelectQuality
        ? context.l10n.downloadAskQualitySubtitle
        : context.l10n.downloadSelectServiceToEnable,
    value: settings.askQualityBeforeDownload,
    enabled: hasDownloadExtensions && canSelectQuality,
    onChanged: (value) => _notifier.setAskQualityBeforeDownload(value),
  );

  Widget _qualityRow(QualityOption quality) {
    final display = qualityOptionDisplay(context, quality);
    return _QualityOption(
      title: display.label,
      subtitle: display.description,
      icon: display.icon,
      isSelected: settings.audioQuality == quality.id,
      onTap: () => _notifier.setAudioQuality(quality.id),
      showDivider: true,
    );
  }

  Widget _fakeHiResRow() => SettingsSwitchItem(
    icon: Icons.verified_outlined,
    title: context.l10n.downloadRedownloadFakeHiRes,
    // Material's drawing shows the check; one line keeps its promise.
    subtitle: materialRefreshedLayout(context)
        ? context.l10n.downloadRedownloadFakeHiResHint
        : context.l10n.downloadRedownloadFakeHiResSubtitle,
    value: settings.redownloadFakeHiRes,
    onChanged: (value) => _notifier.setRedownloadFakeHiRes(value),
  );

  Widget _autoConvertRow() => SettingsSwitchItem(
    icon: Icons.auto_fix_high_outlined,
    title: context.l10n.downloadAutoConvert,
    subtitle: materialRefreshedLayout(context)
        ? context.l10n.downloadAutoConvertHint
        : context.l10n.downloadAutoConvertAllFormatsSubtitle,
    value: settings.autoConvertDownloads,
    onChanged: (value) => _notifier.setAutoConvertDownloads(value),
    showDivider: settings.autoConvertDownloads,
  );

  Widget _convertFormatRow() => SettingsChoiceItem<String>(
    icon: Icons.audio_file_outlined,
    title: context.l10n.downloadAutoConvertFormat,
    description: context.l10n.downloadAutoConvertOutputSubtitle,
    subtitle: autoConvertFormatLabel(settings.autoConvertFormat),
    selected: normalizeAutoConvertFormat(settings.autoConvertFormat),
    choices: _autoConvertFormatChoices(context),
    bottomSpacing: 8,
    onSelected: _notifier.setAutoConvertFormat,
  );

  Widget _bitDepthRow() => SettingsChoiceItem<int>(
    icon: Icons.high_quality_outlined,
    title: context.l10n.downloadAutoConvertMaxBitDepth,
    description: context.l10n.downloadAutoConvertFlacLimitsSubtitle,
    subtitle: losslessBitDepthLabel(
      settings.autoConvertMaxBitDepth == 0
          ? null
          : settings.autoConvertMaxBitDepth,
      originalLabel: context.l10n.trackConvertOriginal,
    ),
    selected: settings.autoConvertMaxBitDepth,
    choices: [
      for (final depth in [0, ...losslessConversionBitDepthOptions])
        AppChoice(
          depth,
          Icons.high_quality_outlined,
          losslessBitDepthLabel(
            depth == 0 ? null : depth,
            originalLabel: context.l10n.trackConvertOriginal,
          ),
        ),
    ],
    onSelected: _notifier.setAutoConvertMaxBitDepth,
  );

  Widget _sampleRateRow() => SettingsChoiceItem<int>(
    icon: Icons.graphic_eq,
    title: context.l10n.downloadAutoConvertMaxSampleRate,
    description: context.l10n.downloadAutoConvertFlacLimitsSubtitle,
    subtitle: losslessSampleRateLabel(
      settings.autoConvertMaxSampleRate == 0
          ? null
          : settings.autoConvertMaxSampleRate,
      originalLabel: context.l10n.trackConvertOriginal,
    ),
    selected: settings.autoConvertMaxSampleRate,
    choices: [
      for (final rate in [0, ...losslessConversionSampleRateOptions])
        AppChoice(
          rate,
          Icons.graphic_eq,
          losslessSampleRateLabel(
            rate == 0 ? null : rate,
            originalLabel: context.l10n.trackConvertOriginal,
          ),
        ),
    ],
    onSelected: _notifier.setAutoConvertMaxSampleRate,
  );

  Widget _smartDitherRow() => SettingsSwitchItem(
    icon: Icons.auto_fix_high_outlined,
    title: context.l10n.downloadAutoConvertSmartDither,
    subtitle: context.l10n.trackConvertDitherSmartDescription,
    value: settings.autoConvertSmartDither,
    onChanged: (value) => _notifier.setAutoConvertSmartDither(value),
  );

  Widget _ditherTypeRow() => DitherTypeChoice(
    title: context.l10n.trackConvertDitherSmartType,
    plainDescription: context.l10n.trackConvertDitherPlainDescription,
    highPassDescription: context.l10n.trackConvertDitherHighPassDescription,
    highPass: settings.autoConvertSmartDitherHighPass,
    enabled: settings.autoConvertSmartDither,
    onChanged: (value) => _notifier.setAutoConvertSmartDitherHighPass(value),
  );

  Widget _bitrateRow() => SettingsChoiceItem<String>(
    icon: Icons.speed_outlined,
    title: context.l10n.downloadAutoConvertBitrate,
    description: context.l10n.downloadAutoConvertBitrateSubtitle,
    selected: normalizeAutoConvertBitrate(settings.autoConvertBitrate),
    choices: [
      for (final bitrate in autoConvertBitrates)
        AppChoice(
          bitrate,
          Icons.speed_outlined,
          bitrate.replaceAll('k', ' kbps'),
        ),
    ],
    bottomSpacing: 8,
    onSelected: _notifier.setAutoConvertBitrate,
    showDivider: false,
  );

  Widget _networkRow() => SettingsChoiceItem<String>(
    icon: Icons.wifi,
    title: context.l10n.settingsDownloadNetwork,
    description: context.l10n.settingsDownloadNetworkSubtitle,
    subtitle: settings.downloadNetworkMode == 'wifi_only'
        ? context.l10n.settingsDownloadNetworkWifiOnly
        : context.l10n.settingsDownloadNetworkAny,
    selected: settings.downloadNetworkMode == 'wifi_only' ? 'wifi_only' : 'any',
    choices: [
      AppChoice(
        'any',
        Icons.signal_cellular_alt,
        context.l10n.settingsDownloadNetworkAny,
        subtitle: context.l10n.downloadNetworkAnySubtitle,
      ),
      AppChoice(
        'wifi_only',
        Icons.wifi,
        context.l10n.settingsDownloadNetworkWifiOnly,
        subtitle: context.l10n.downloadNetworkWifiOnlySubtitle,
      ),
    ],
    onSelected: _notifier.setDownloadNetworkMode,
  );

  Widget _concurrentRow() => SettingsChoiceItem<int>(
    icon: Icons.dynamic_feed_outlined,
    title: context.l10n.settingsConcurrentDownloads,
    description: context.l10n.settingsConcurrentDownloadsSubtitle,
    subtitle: settings.concurrentDownloads <= 1
        ? context.l10n.concurrentDownloadsOne
        : context.l10n.concurrentDownloadsCount(settings.concurrentDownloads),
    selected: settings.concurrentDownloads,
    choices: [
      for (final count in const [1, 2, 3])
        AppChoice(
          count,
          switch (count) {
            1 => Icons.looks_one_outlined,
            2 => Icons.looks_two_outlined,
            _ => Icons.looks_3_outlined,
          },
          count == 1
              ? context.l10n.concurrentDownloadsOne
              : context.l10n.concurrentDownloadsCount(count),
        ),
    ],
    onSelected: _notifier.setConcurrentDownloads,
  );

  Widget _nativeWorkerRow() => SettingsSwitchItem(
    icon: Icons.downloading_outlined,
    title: context.l10n.downloadNativeWorker,
    subtitle: !hasDownloadExtensions
        ? context.l10n.extensionsNoDownloadProvider
        : materialRefreshedLayout(context)
        ? context.l10n.downloadNativeWorkerHint
        : context.l10n.downloadNativeWorkerSubtitle,
    value: settings.nativeDownloadWorkerEnabled && nativeWorkerAvailable,
    enabled: nativeWorkerAvailable,
    onChanged: (value) => _notifier.setNativeDownloadWorkerEnabled(value),
  );

  Widget _compatibilityRow() => SettingsSwitchItem(
    icon: Icons.security_outlined,
    title: context.l10n.downloadNetworkCompatibilityMode,
    // Material says when to turn it on; the switch shows the state.
    subtitle: materialRefreshedLayout(context)
        ? context.l10n.downloadNetworkCompatibilityModeHint
        : settings.networkCompatibilityMode
        ? context.l10n.downloadNetworkCompatibilityModeEnabled
        : context.l10n.downloadNetworkCompatibilityModeDisabled,
    value: settings.networkCompatibilityMode,
    onChanged: (value) => _notifier.setNetworkCompatibilityMode(value),
  );

  Widget _localNetworkRow() => SettingsSwitchItem(
    icon: Icons.lan_outlined,
    title: context.l10n.downloadAllowLocalNetwork,
    subtitle: materialRefreshedLayout(context)
        ? context.l10n.downloadAllowLocalNetworkHint
        : settings.allowLocalNetwork
        ? context.l10n.downloadAllowLocalNetworkEnabled
        : context.l10n.downloadAllowLocalNetworkDisabled,
    value: settings.allowLocalNetwork,
    onChanged: (value) {
      _notifier.setAllowLocalNetwork(value);
      // Android 17 also gates extension sockets to LAN hosts.
      if (value) {
        LocalNetworkAccess.instance.ensureGranted().ignore();
      }
    },
    showDivider: false,
  );

  Widget _autoFallbackRow() => SettingsSwitchItem(
    icon: Icons.sync,
    title: context.l10n.optionsAutoFallback,
    subtitle: context.l10n.optionsAutoFallbackSubtitle,
    value: settings.autoFallback,
    onChanged: (v) => _notifier.setAutoFallback(v),
  );

  Widget _fallbackExtensionsRow() => SettingsItem(
    icon: Icons.extension_outlined,
    title: context.l10n.downloadFallbackExtensions,
    subtitle: [
      context.l10n.downloadFallbackExtensionsSubtitle,
      if (!settings.autoFallback)
        context.l10n.downloadFallbackNeedsAutoFallback,
    ].join('\n\n'),
    onTap: () =>
        pushPage<void>(context, (_) => const DownloadFallbackExtensionsPage()),
    showDivider: false,
  );

  Widget _regionRow() => SettingsItem(
    icon: Icons.public,
    title: context.l10n.downloadSongLinkRegion,
    subtitle: _getSongLinkRegionLabel(context, settings.songLinkRegion),
    onTap: () =>
        _showSongLinkRegionPicker(context, ref, settings.songLinkRegion),
  );

  Widget _autoExportRow() => SettingsSwitchItem(
    icon: Icons.file_download_outlined,
    title: context.l10n.settingsAutoExportFailed,
    subtitle: context.l10n.settingsAutoExportFailedSubtitle,
    value: settings.autoExportFailedDownloads,
    onChanged: (value) => _notifier.setAutoExportFailedDownloads(value),
    showDivider: false,
  );

  String _regionCountryName(BuildContext context, String code) {
    final l10n = context.l10n;
    switch (code) {
      case 'US':
        return l10n.regionCountryUS;
      case 'GB':
        return l10n.regionCountryGB;
      case 'FR':
        return l10n.regionCountryFR;
      case 'DE':
        return l10n.regionCountryDE;
      case 'JP':
        return l10n.regionCountryJP;
      case 'KR':
        return l10n.regionCountryKR;
      case 'IN':
        return l10n.regionCountryIN;
      case 'ID':
        return l10n.regionCountryID;
      case 'BR':
        return l10n.regionCountryBR;
      case 'MX':
        return l10n.regionCountryMX;
      case 'AU':
        return l10n.regionCountryAU;
      case 'CA':
        return l10n.regionCountryCA;
      case 'XK':
        return l10n.regionCountryXK;
      default:
        return code;
    }
  }

  String _getSongLinkRegionLabel(BuildContext context, String code) {
    final normalized = code.trim().toUpperCase();
    final effective = normalized.isEmpty ? 'US' : normalized;
    final name = _regionCountryName(context, effective);
    return name == effective ? effective : '$effective - $name';
  }

  List<AppChoice<String>> _autoConvertFormatChoices(BuildContext context) => [
    for (final format in autoConvertFormats)
      AppChoice(
        format,
        format == 'opus'
            ? Icons.graphic_eq
            : format == 'aac'
            ? Icons.album_outlined
            : Icons.audiotrack,
        autoConvertFormatLabel(format),
        subtitle: switch (format) {
          'aac' => context.l10n.downloadAutoConvertM4aSubtitle,
          'opus' => context.l10n.downloadAutoConvertOpusSubtitle,
          'flac' => context.l10n.downloadAutoConvertFlacSubtitle,
          'alac' => context.l10n.downloadAutoConvertAlacSubtitle,
          _ => context.l10n.downloadAutoConvertMp3Subtitle,
        },
      ),
  ];

  void _showSongLinkRegionPicker(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) {
    const regions = [
      'AD',
      'AE',
      'AG',
      'AL',
      'AM',
      'AO',
      'AR',
      'AT',
      'AU',
      'AZ',
      'BA',
      'BB',
      'BD',
      'BE',
      'BF',
      'BG',
      'BH',
      'BI',
      'BJ',
      'BN',
      'BO',
      'BR',
      'BS',
      'BT',
      'BW',
      'BZ',
      'CA',
      'CD',
      'CG',
      'CH',
      'CI',
      'CL',
      'CM',
      'CO',
      'CR',
      'CV',
      'CW',
      'CY',
      'CZ',
      'DE',
      'DJ',
      'DK',
      'DM',
      'DO',
      'DZ',
      'EC',
      'EE',
      'EG',
      'ES',
      'ET',
      'FI',
      'FJ',
      'FM',
      'FR',
      'GA',
      'GB',
      'GD',
      'GE',
      'GH',
      'GM',
      'GN',
      'GQ',
      'GR',
      'GT',
      'GW',
      'GY',
      'HK',
      'HN',
      'HR',
      'HT',
      'HU',
      'ID',
      'IE',
      'IL',
      'IN',
      'IQ',
      'IS',
      'IT',
      'JM',
      'JO',
      'JP',
      'KE',
      'KG',
      'KH',
      'KI',
      'KM',
      'KN',
      'KR',
      'KW',
      'KZ',
      'LA',
      'LB',
      'LC',
      'LI',
      'LK',
      'LR',
      'LS',
      'LT',
      'LU',
      'LV',
      'LY',
      'MA',
      'MC',
      'MD',
      'ME',
      'MG',
      'MH',
      'MK',
      'ML',
      'MN',
      'MO',
      'MR',
      'MT',
      'MU',
      'MV',
      'MW',
      'MX',
      'MY',
      'MZ',
      'NA',
      'NE',
      'NG',
      'NI',
      'NL',
      'NO',
      'NP',
      'NR',
      'NZ',
      'OM',
      'PA',
      'PE',
      'PG',
      'PH',
      'PK',
      'PL',
      'PS',
      'PT',
      'PW',
      'PY',
      'QA',
      'RO',
      'RS',
      'RW',
      'SA',
      'SB',
      'SC',
      'SE',
      'SG',
      'SI',
      'SK',
      'SL',
      'SM',
      'SN',
      'SR',
      'ST',
      'SV',
      'SZ',
      'TD',
      'TG',
      'TH',
      'TJ',
      'TL',
      'TN',
      'TO',
      'TR',
      'TT',
      'TV',
      'TW',
      'TZ',
      'UA',
      'UG',
      'US',
      'UY',
      'UZ',
      'VC',
      'VE',
      'VN',
      'VU',
      'WS',
      'XK',
      'ZA',
      'ZM',
      'ZW',
    ];
    final normalizedCurrent = current.trim().toUpperCase();
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.downloadSongLinkRegion,
      subtitle: context.l10n.downloadSongLinkRegionDesc,
      builder: (context, controller) => _RegionPickerSheet(
        scrollController: controller,
        regions: regions,
        selected: normalizedCurrent,
        countryNameOf: (context, code) => _regionCountryName(context, code),
        onSelected: (code) {
          ref.read(settingsProvider.notifier).setSongLinkRegion(code);
          Navigator.pop(context);
        },
      ),
    );
  }
}
