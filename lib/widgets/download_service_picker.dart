import 'dart:async';
import 'dart:io';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/error_card.dart' show EmptyState;
import 'package:mornye/widgets/extension_health.dart' show extensionHealthColor;
import 'package:mornye/widgets/link/link_actions.dart' show linkDesktopName;
import 'package:mornye/widgets/link/link_download_to_host.dart'
    show watchLinkDownloadHost;
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_choice_settle.dart';
import 'package:mornye/widgets/song_action_sheet.dart';
import 'package:mornye/widgets/tv_navigation.dart';

class DownloadServicePicker extends ConsumerStatefulWidget {
  final String? trackName;
  final String? artistName;
  final String? coverUrl;
  final void Function(String quality, String service) onSelect;

  /// Downloads on the paired host that runs downloads instead of this
  /// device, with the host's own extensions and Settings. With it and such
  /// a host, the picker asks where to download. A phone has such a host;
  /// the desktop app has none.
  final VoidCallback? onSelectOnHost;
  final String? recommendedService;

  const DownloadServicePicker({
    super.key,
    this.trackName,
    this.artistName,
    this.coverUrl,
    required this.onSelect,
    this.onSelectOnHost,
    this.recommendedService,
  });

  @override
  ConsumerState<DownloadServicePicker> createState() =>
      _DownloadServicePickerState();

  static void show(
    BuildContext context, {
    String? trackName,
    String? artistName,
    String? coverUrl,
    String? recommendedService,
    required void Function(String quality, String service) onSelect,
    VoidCallback? onSelectOnHost,
  }) {
    final mornye = context.isMornye;

    showAppModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      // The refreshed Material sheet draws the shared handle.
      showDragHandle: !mornye && !materialRefreshedLayout(context),
      // Phones float the glass above the home indicator; the desktop dialog
      // draws its own glass around the picker.
      mornyeGlass: isDesktopPlatform,
      // Explicit constraints replace the theme's, so repeat its tablet width.
      constraints: BoxConstraints(
        maxWidth: 640,
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      builder: (context) {
        final picker = DownloadServicePicker(
          trackName: trackName,
          artistName: artistName,
          coverUrl: coverUrl,
          onSelect: onSelect,
          onSelectOnHost: onSelectOnHost,
          recommendedService: recommendedService,
        );
        if (!context.isMornye) return picker;
        // The computer layout sets its own margins in the panel.
        if (isDesktopPlatform) return picker;
        final content = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppSheetHandle(),
            Flexible(child: picker),
          ],
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: MornyeGlassPanel.overlay(refracts: false, child: content),
        );
      },
    );
  }
}

class _DownloadServicePickerState extends ConsumerState<DownloadServicePicker>
    with SingleTickerProviderStateMixin, SheetChoiceSettle {
  late String _selectedService;

  /// The quality row picked in the refreshed sheet; further taps wait for
  /// the sheet to close.
  String? _pickedRow;

  /// The host was chosen over this device.
  bool _onHost = false;

  /// The name of the host this picker can download on, or null.
  String? _hostName() {
    if (widget.onSelectOnHost == null) return null;
    final host = watchLinkDownloadHost(ref);
    return host == null ? null : linkDesktopName(host);
  }

  /// Closes the picker and downloads on the host, which picks the service,
  /// format and quality from its own Settings.
  void _downloadOnHost(BuildContext context) {
    final onHost = widget.onSelectOnHost;
    Navigator.pop(context);
    onHost?.call();
  }

  /// This device or the host; with the host chosen, what it downloads with.
  Widget _destination(BuildContext context, String hostName) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final labels = [l10n.linkDownloadDestinationThisDevice, hostName];
    void choose(bool onHost) {
      if (_onHost == onHost || _pickedRow != null) return;
      setState(() => _onHost = onHost);
    }

    return Semantics(
      key: const ValueKey('download-picker-destination'),
      label: l10n.linkDownloadDestinationTitle,
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (context.isMornye)
            MornyeSegmentedControl(
              labels: labels,
              selectedIndex: _onHost ? 1 : 0,
              onChanged: (index) => choose(index == 1),
            )
          else
            SegmentedButton<bool>(
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(labels[0]),
                  icon: const Icon(Icons.smartphone),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(labels[1]),
                  icon: const Icon(Icons.dns_outlined),
                ),
              ],
              selected: {_onHost},
              onSelectionChanged: (value) => choose(value.first),
            ),
          if (_onHost) ...[
            const SizedBox(height: 6),
            Text(
              l10n.linkDownloadPickerHostNote(hostName),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The button that sends the download to the host [hostName].
  Widget _hostButton(BuildContext context, String hostName) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      key: const ValueKey('download-picker-on-host'),
      onPressed: () => _downloadOnHost(context),
      icon: const AppIcon.adaptive(Icons.dns_outlined),
      label: Text(context.l10n.linkDownloadOnDesktop(hostName)),
    ),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(extensionProvider.notifier);
      for (final extension in ref.read(extensionProvider).downloadProviders()) {
        if (extension.hasServiceHealth) {
          unawaited(notifier.checkExtensionHealth(extension.id));
        }
      }
    });
    _selectedService = resolveEffectiveDownloadService(
      ref.read(settingsProvider).defaultService,
      ref.read(extensionProvider),
      recommendedService: widget.recommendedService,
    );
  }

  List<QualityOption> _getQualityOptions(List<Extension> downloadExtensions) {
    final ext = downloadExtensions
        .where((e) => e.id == _selectedService)
        .firstOrNull;
    if (ext != null && ext.qualityOptions.isNotEmpty) {
      return ext.qualityOptions;
    }

    return const [];
  }

  void _selectService(Extension extension) {
    if (_selectedService == extension.id || _pickedRow != null) return;
    setState(() => _selectedService = extension.id);
    if (extension.hasServiceHealth) {
      unawaited(
        ref.read(extensionProvider.notifier).checkExtensionHealth(extension.id),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Health updates belong to the individual service rows.
    ref.watch(
      extensionProvider.select((s) => (s.extensions, s.providerPriority)),
    );
    final state = ref.read(extensionProvider);
    final downloadExtensions = state.downloadProviders();
    if (!downloadExtensions.any((ext) => ext.id == _selectedService)) {
      _selectedService = resolveEffectiveDownloadService(
        ref.read(settingsProvider).defaultService,
        state,
        recommendedService: widget.recommendedService,
      );
    }
    final hostName = _hostName();
    final hasProviders = downloadExtensions.isNotEmpty;
    final qualityOptions = _getQualityOptions(downloadExtensions);
    if (context.isMornye && isDesktopPlatform) {
      return _buildDesktop(context, downloadExtensions, qualityOptions);
    }
    if (materialRefreshedLayout(context)) {
      return _buildRefreshed(
        context,
        downloadExtensions,
        qualityOptions,
        hostName,
      );
    }
    final onHost = _onHost && hostName != null;
    final qualityRows = [
      for (final quality in qualityOptions)
        if (qualityOptionDisplay(context, quality) case final display)
          _QualityOption(
            title: display.label,
            subtitle: display.description,
            icon: display.icon,
            onTap: () {
              Navigator.pop(context);
              widget.onSelect(quality.id, _selectedService);
            },
          ),
      // A provider without quality choices downloads at the saved quality,
      // as it does when the app does not ask.
      if (qualityOptions.isEmpty && hasProviders)
        _QualityOption(
          title: context.l10n.dialogDownload,
          subtitle: context.l10n.downloadNoQualityChoices,
          icon: Icons.download,
          onTap: () {
            Navigator.pop(context);
            widget.onSelect(
              ref.read(settingsProvider).audioQuality,
              _selectedService,
            );
          },
        ),
    ];

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.trackName != null) ...[
              _TrackInfoHeader(
                trackName: widget.trackName!,
                artistName: widget.artistName,
                coverUrl: widget.coverUrl,
              ),
              if (context.isMornye)
                Divider(
                  height: 1,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
            ],

            if (hostName != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Text(
                  context.l10n.linkDownloadDestinationTitle,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _destination(context, hostName),
              ),
            ],

            // The host downloads with its own extensions and Settings: this
            // device's services and qualities do not apply.
            if (onHost)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: _hostButton(context, hostName),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Text(
                  context.l10n.downloadFrom,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: hasProviders
                    ? Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final ext in downloadExtensions)
                            _ServiceChip(
                              key: ValueKey(ext.id),
                              label: ext.displayName,
                              isRecommended:
                                  widget.recommendedService == ext.id,
                              healthServiceId: ext.hasServiceHealth
                                  ? ext.id
                                  : null,
                              isSelected: _selectedService == ext.id,
                              onTap: () => _selectService(ext),
                              iconPath: ext.iconPath,
                            ),
                        ],
                      )
                    : _NoDownloadProviderHint(
                        primaryText: context.l10n.extensionsNoDownloadProvider,
                        secondaryText: context.l10n.storeAddRepoDescription,
                      ),
              ),
              if (hasProviders) ...[
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    24,
                    context.isMornye ? 24 : 16,
                    24,
                    context.isMornye ? 12 : 8,
                  ),
                  child: Text(
                    context.l10n.downloadSelectQuality,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (context.isMornye)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: RepaintBoundary(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < qualityRows.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 0.5,
                                indent: 52,
                                endIndent: 16,
                                color: MornyeTheme.metadataDividerColor(
                                  context,
                                ),
                              ),
                            qualityRows[i],
                          ],
                        ],
                      ),
                    ),
                  )
                else
                  SettingsGroup(connected: true, children: qualityRows),
              ],
            ],

            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  /// The refreshed Material sheet at any size: the song, the services as
  /// choice chips and the qualities as one connected group. A new service
  /// changes the group as one move; a picked quality shows a check first.
  Widget _buildRefreshed(
    BuildContext context,
    List<Extension> downloadExtensions,
    List<QualityOption> qualityOptions,
    String? hostName,
  ) {
    final l10n = context.l10n;
    final onHost = _onHost && hostName != null;
    final trackName = widget.trackName;
    final artistName = widget.artistName;
    // A provider without quality choices downloads at the saved quality.
    final choices = <(String?, IconData, String, String)>[
      for (final quality in qualityOptions)
        if (qualityOptionDisplay(context, quality) case final display)
          (quality.id, display.icon, display.label, display.description),
      if (qualityOptions.isEmpty && downloadExtensions.isNotEmpty)
        (
          null,
          Icons.download,
          l10n.dialogDownload,
          l10n.downloadNoQualityChoices,
        ),
    ];
    final rows = [
      for (final (id, icon, title, subtitle) in choices)
        if ('download-quality-${id ?? 'saved'}' case final key)
          SettingsItem.choice(
            key: ValueKey(key),
            icon: icon,
            title: title,
            subtitle: subtitle.isEmpty ? null : subtitle,
            selected: _pickedRow == key,
            onTap: () => _pickQuality(
              key,
              id ?? ref.read(settingsProvider).audioQuality,
            ),
          ),
    ];
    // A new service's rows fade through the old ones on the effects spring
    // while the group takes its new height; the same rows do not move.
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final size = AppMotion.surface(context);
    final group = KeyedSubtree(
      key: ValueKey(choices.map((choice) => choice.$1).join('\n')),
      child: SettingsGroup(connected: true, children: rows),
    );
    // Reduced motion swaps the rows outright.
    final qualities = size.duration == Duration.zero
        ? group
        : AnimatedSize(
            duration: size.duration,
            curve: size.curve,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: fade.duration,
              // The old rows are nearly gone before the new ones come in, so
              // their text never reads through each other.
              switchInCurve: Interval(0.2, 1, curve: fade.curve),
              switchOutCurve: Interval(0.6, 1, curve: fade.leaving),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, ?current],
              ),
              child: group,
            ),
          );

    // The handle and the song stay put, so a drag there closes the sheet
    // however long the list under them.
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSheetHandle(),
          if (trackName != null)
            SongSheetHeader(
              title: trackName,
              coverUrl: widget.coverUrl,
              artist: artistName == null ? null : Text(artistName),
            ),
          Flexible(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hostName != null) ...[
                    SettingsSectionHeader(
                      title: l10n.linkDownloadDestinationTitle,
                    ),
                    SheetGroupInset(child: _destination(context, hostName)),
                  ],
                  // The host downloads with its own extensions and Settings:
                  // this device's services and qualities do not apply.
                  if (onHost) ...[
                    SizedBox(height: context.tokens.gapLg),
                    SheetGroupInset(child: _hostButton(context, hostName)),
                  ] else ...[
                    SettingsSectionHeader(title: l10n.downloadFrom),
                    if (downloadExtensions.isEmpty)
                      SheetGroupInset(
                        child: EmptyState(
                          icon: Icons.extension_outlined,
                          title: l10n.extensionsNoDownloadProvider,
                          message: l10n.storeAddRepoDescription,
                          inline: true,
                        ),
                      )
                    else
                      // The chips in one box, as the sheet's other choices are.
                      SettingsGroup(
                        connected: true,
                        children: [
                          SizedBox(
                            width: double.infinity,
                            child: Padding(
                              padding: EdgeInsets.all(
                                context.tokens.rowPaddingH,
                              ),
                              // The chosen fill travels to the new service.
                              child: AppChoiceChipGroup(
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final ext in downloadExtensions)
                                      AppChoiceChip(
                                        key: ValueKey(ext.id),
                                        label: Text(ext.displayName),
                                        selected: _selectedService == ext.id,
                                        singleChoice: true,
                                        leading: _serviceMarks(ext),
                                        recommended:
                                            widget.recommendedService == ext.id,
                                        onSelected: (_) => _selectService(ext),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    if (rows.isNotEmpty) ...[
                      SettingsSectionHeader(title: l10n.downloadSelectQuality),
                      qualities,
                    ],
                  ],
                  SizedBox(height: context.tokens.gapLg),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A refreshed chip's leading marks: the health dot, then the service's
  /// icon.
  Widget? _serviceMarks(Extension extension) {
    final iconPath = extension.iconPath;
    if (!extension.hasServiceHealth && iconPath == null) return null;
    final cache = (18 * MediaQuery.devicePixelRatioOf(context)).ceil();
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    // Until the picture is decoded its slot is a quiet tile, not a hole.
    final waiting = ColoredBox(
      color: Theme.of(
        context,
      ).colorScheme.onSurfaceVariant.withValues(alpha: 0.16),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (extension.hasServiceHealth) _ChipHealthDot(serviceId: extension.id),
        if (iconPath != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Image.file(
              File(iconPath),
              width: 18,
              height: 18,
              cacheWidth: cache,
              cacheHeight: cache,
              fit: BoxFit.cover,
              frameBuilder: (context, picture, frame, sync) => sync
                  ? picture
                  : Stack(
                      fit: StackFit.passthrough,
                      children: [
                        Positioned.fill(
                          child: AnimatedOpacity(
                            opacity: frame == null ? 1 : 0,
                            duration: fade.duration,
                            curve: fade.curve,
                            child: waiting,
                          ),
                        ),
                        AnimatedOpacity(
                          opacity: frame == null ? 0 : 1,
                          duration: fade.duration,
                          curve: fade.curve,
                          child: picture,
                        ),
                      ],
                    ),
              errorBuilder: (_, _, _) =>
                  const AppIcon(Icons.extension, size: 18),
            ),
          ),
      ],
    );
  }

  /// Marks the row [key] and closes once its check has moved there, on the
  /// shared settle beat.
  void _pickQuality(String key, String quality) {
    if (_pickedRow != null) return;
    settleThen(() => _finishPick(quality), show: () => _pickedRow = key);
    // Where the sheet closes at once, this still holds a second tap.
    _pickedRow = key;
  }

  void _finishPick(String quality) {
    if (!mounted) return;
    Navigator.pop(context);
    widget.onSelect(quality, _selectedService);
  }

  /// Mornye on a computer: a small panel with the song over a hairline,
  /// services as checked rows, qualities as plain rows that download, and
  /// Cancel at the bottom end.
  Widget _buildDesktop(
    BuildContext context,
    List<Extension> downloadExtensions,
    List<QualityOption> qualityOptions,
  ) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final trackName = widget.trackName;
    final download = AppIcon.adaptive(
      Icons.download,
      size: 15,
      color: colorScheme.onSurfaceVariant,
    );
    // A provider without quality choices downloads at the saved quality.
    final choices = <(String?, IconData, String, String)>[
      for (final quality in qualityOptions)
        if (qualityOptionDisplay(context, quality) case final display)
          (
            quality.id,
            mornyeIconFor(display.icon),
            display.label,
            display.description,
          ),
      if (qualityOptions.isEmpty && downloadExtensions.isNotEmpty)
        (
          null,
          CupertinoIcons.arrow_down_circle,
          l10n.dialogDownload,
          l10n.downloadNoQualityChoices,
        ),
    ];
    final qualityRows = [
      for (final (i, (id, icon, title, subtitle)) in choices.indexed)
        DesktopPlainRow(
          key: ValueKey('download-quality-${id ?? 'saved'}'),
          icon: icon,
          title: title,
          subtitle: subtitle,
          trailing: download,
          rule: i < choices.length - 1,
          onTap: () {
            Navigator.pop(context);
            widget.onSelect(
              id ?? ref.read(settingsProvider).audioQuality,
              _selectedService,
            );
          },
        ),
    ];
    return SingleChildScrollView(
      key: const ValueKey('download-picker-desktop'),
      padding: const EdgeInsets.fromLTRB(
        desktopSheetEdge,
        18,
        desktopSheetEdge,
        0,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (trackName != null) ...[
            _DesktopTrackHeader(
              trackName: trackName,
              artistName: widget.artistName,
              coverUrl: widget.coverUrl,
            ),
            const SizedBox(height: 12),
            const DesktopHairline(),
          ],
          DesktopSheetHeading(l10n.downloadFrom),
          if (downloadExtensions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    l10n.extensionsNoDownloadProvider,
                    style: TextStyle(
                      fontSize: 13,
                      height: 16 / 13,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    l10n.storeAddRepoDescription,
                    style: TextStyle(
                      fontSize: 11,
                      height: 14 / 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          else
            for (final (i, ext) in downloadExtensions.indexed)
              DesktopSheetChoiceRow(
                key: ValueKey(ext.id),
                label: ext.displayName,
                selected: _selectedService == ext.id,
                leading: _DesktopServiceIcon(iconPath: ext.iconPath),
                labelTrailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    if (widget.recommendedService == ext.id)
                      Tooltip(
                        message:
                            '${ext.displayName} (${l10n.choiceRecommended})',
                        excludeFromSemantics: true,
                        child: Icon(
                          CupertinoIcons.star_fill,
                          semanticLabel: l10n.choiceRecommended,
                          size: 10,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    if (ext.hasServiceHealth)
                      _ServiceHealthDot(serviceId: ext.id),
                  ],
                ),
                rule: i < downloadExtensions.length - 1,
                onTap: () => _selectService(ext),
              ),
          if (qualityRows.isNotEmpty) ...[
            const SizedBox(height: 6),
            DesktopSheetHeading(l10n.downloadSelectQuality),
            ...qualityRows,
          ],
          DesktopSheetButtons(
            children: [
              DesktopPushButton(
                label: l10n.dialogCancel,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The song a computer's picker downloads: a 40 pt cover, a 13 pt bold
/// title and an 11 pt gray artist, each on two lines at most.
class _DesktopTrackHeader extends StatelessWidget {
  const _DesktopTrackHeader({
    required this.trackName,
    this.artistName,
    this.coverUrl,
  });

  final String trackName;
  final String? artistName;
  final String? coverUrl;

  static const double _cover = 40;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final coverUrl = this.coverUrl;
    final artistName = this.artistName;
    final cache = (_cover * MediaQuery.devicePixelRatioOf(context)).ceil();
    final placeholder = ColoredBox(
      color: colorScheme.onSurface.withValues(alpha: 0.08),
      child: Icon(
        CupertinoIcons.music_note,
        size: 18,
        color: colorScheme.onSurfaceVariant,
      ),
    );
    return Row(
      children: [
        ClipPath(
          clipper: const ShapeBorderClipper(shape: MornyeSquircleBorder(4)),
          child: SizedBox.square(
            dimension: _cover,
            child: coverUrl == null
                ? placeholder
                : Image.network(
                    coverUrl,
                    cacheWidth: cache,
                    cacheHeight: cache,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => placeholder,
                  ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                trackName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 16 / 13,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              if (artistName != null)
                Text(
                  artistName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    height: 14 / 11,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A service's own 16 pt icon, or a gray grid glyph without one.
class _DesktopServiceIcon extends StatelessWidget {
  const _DesktopServiceIcon({this.iconPath});

  final String? iconPath;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(
      CupertinoIcons.square_grid_2x2,
      size: 15,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final iconPath = this.iconPath;
    if (iconPath == null) return fallback;
    final cache = (16 * MediaQuery.devicePixelRatioOf(context)).ceil();
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Image.file(
        File(iconPath),
        width: 16,
        height: 16,
        cacheWidth: cache,
        cacheHeight: cache,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

/// Icon, localized label and description of a download quality option.
({IconData icon, String label, String description}) qualityOptionDisplay(
  BuildContext context,
  QualityOption quality,
) {
  final l10n = context.l10n;
  final id = quality.id.toUpperCase();
  return switch (id) {
    'LOSSLESS' => (
      icon: Icons.music_note,
      label: l10n.qualityFlacLossless,
      description: l10n.qualityFlacLosslessSubtitle,
    ),
    'HI_RES' => (
      icon: Icons.high_quality,
      label: l10n.qualityHiResFlac,
      description: l10n.qualityHiResFlacSubtitle,
    ),
    'HI_RES_LOSSLESS' => (
      icon: Icons.four_k,
      label: l10n.qualityHiResFlacMax,
      description: l10n.qualityHiResFlacMaxSubtitle,
    ),
    _ => (
      icon: id.startsWith('MP3_') || id == 'MP3'
          ? Icons.audiotrack
          : id.startsWith('OPUS_') || id == 'OPUS'
          ? Icons.graphic_eq
          : Icons.music_note,
      label: quality.label,
      description: quality.description ?? '',
    ),
  };
}

class _QualityOption extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const _QualityOption({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (context.isMornye) {
      return CupertinoButton(
        padding: const EdgeInsets.all(16),
        onPressed: onTap,
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Icon(
                mornyeIconFor(icon),
                color: colorScheme.primary,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              CupertinoIcons.right_chevron,
              size: 14,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      );
    }
    // A row of the sheet's connected group, like the other menus.
    return SettingsItem(
      icon: icon,
      title: title,
      subtitle: subtitle.isEmpty ? null : subtitle,
      onTap: onTap,
    );
  }
}

class _ServiceChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final bool isRecommended;
  final VoidCallback? onTap;
  final String? iconPath;
  final String? healthServiceId;

  const _ServiceChip({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.isRecommended = false,
    this.iconPath,
    this.healthServiceId,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final recommended = context.l10n.choiceRecommended;
    final accessibleLabel = isRecommended ? '$label ($recommended)' : label;
    Widget serviceIcon(Widget fallback) {
      final cacheSize = (18 * MediaQuery.devicePixelRatioOf(context)).ceil();
      return ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.file(
          File(iconPath!),
          width: 18,
          height: 18,
          cacheWidth: cacheSize,
          cacheHeight: cacheSize,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }

    if (context.isMornye) {
      final foreground = isSelected
          ? colorScheme.primary
          : colorScheme.onSurface;
      return Semantics(
        button: true,
        selected: isSelected,
        hint: isRecommended ? recommended : null,
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          borderRadius: BorderRadius.circular(24),
          color: isSelected
              ? colorScheme.primary.withValues(alpha: 0.14)
              : colorScheme.onSurface.withValues(alpha: 0.05),
          onPressed: onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isSelected) ...[
                Icon(CupertinoIcons.checkmark, color: foreground, size: 18),
                const SizedBox(width: 8),
              ],
              if (iconPath != null) ...[
                serviceIcon(
                  Icon(
                    CupertinoIcons.square_grid_2x2,
                    size: 18,
                    color: foreground,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (isRecommended) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: accessibleLabel,
                  excludeFromSemantics: true,
                  child: Icon(
                    CupertinoIcons.star_fill,
                    size: 12,
                    color: foreground,
                  ),
                ),
              ],
              if (healthServiceId != null) ...[
                const SizedBox(width: 8),
                _ServiceHealthDot(serviceId: healthServiceId!),
              ],
            ],
          ),
        ),
      );
    }
    // The chip stays compact; the tap area around it is the 48dp minimum.
    // A selection tint, on the fast effects spring.
    final tint = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.linear),
    );
    final chip = AnimatedContainer(
      duration: tint.duration,
      curve: tint.curve,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: isSelected
            ? colorScheme.primaryContainer
            : colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: isSelected
            ? null
            : Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (healthServiceId != null) ...[
            _ServiceHealthDot(serviceId: healthServiceId!),
            const SizedBox(width: 8),
          ],
          if (iconPath != null) ...[
            serviceIcon(
              Icon(
                Icons.extension,
                size: 18,
                color: isSelected
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            accessibleLabel,
            style: TextStyle(
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              color: isSelected
                  ? colorScheme.onPrimaryContainer
                  : colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
    return TvTapTarget(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: context.tokens.minTouchTarget),
        child: Center(widthFactor: 1, heightFactor: 1, child: chip),
      ),
    );
  }
}

class _ServiceHealthDot extends ConsumerWidget {
  final String serviceId;

  const _ServiceHealthDot({required this.serviceId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status =
        ref.watch(
          extensionProvider.select(
            (state) => state.healthStatuses[serviceId]?.status,
          ),
        ) ??
        'unknown';
    final color = _serviceHealthColor(status);
    return Tooltip(
      message: _serviceHealthTooltip(context, status),
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

/// A refreshed chip's health dot, coloured by the shared health roles.
class _ChipHealthDot extends ConsumerWidget {
  const _ChipHealthDot({required this.serviceId});

  final String serviceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status =
        ref.watch(
          extensionProvider.select(
            (state) => state.healthStatuses[serviceId]?.status,
          ),
        ) ??
        'unknown';
    return AppChoiceChipDot(
      color: extensionHealthColor(context, status),
      tooltip: _serviceHealthTooltip(context, status),
    );
  }
}

Color _serviceHealthColor(String status) {
  switch (status) {
    case 'online':
      return const Color(0xFF24D47A);
    case 'degraded':
    case 'unknown':
      return const Color(0xFFFFC247);
    case 'offline':
      return const Color(0xFFFF5A66);
    default:
      return const Color(0xFFFFC247);
  }
}

String _serviceHealthTooltip(BuildContext context, String status) {
  switch (status) {
    case 'online':
      return context.l10n.extensionHealthServiceOnline;
    case 'degraded':
      return context.l10n.extensionHealthServiceDegraded;
    case 'offline':
      return context.l10n.extensionHealthServiceOffline;
    default:
      return context.l10n.extensionHealthServiceUnknown;
  }
}

class _NoDownloadProviderHint extends StatelessWidget {
  final String primaryText;
  final String secondaryText;

  const _NoDownloadProviderHint({
    required this.primaryText,
    required this.secondaryText,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.extension_outlined,
            size: 18,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  primaryText,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  secondaryText,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackInfoHeader extends StatefulWidget {
  final String trackName;
  final String? artistName;
  final String? coverUrl;

  const _TrackInfoHeader({
    required this.trackName,
    this.artistName,
    this.coverUrl,
  });

  @override
  State<_TrackInfoHeader> createState() => _TrackInfoHeaderState();
}

class _TrackInfoHeaderState extends State<_TrackInfoHeader> {
  bool _expanded = false;
  bool _isOverflowing = false;
  (double, TextStyle?, TextScaler, TextDirection, Locale?)? _titleLayout;
  bool _titleOverflows = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _isOverflowing
            ? () => setState(() => _expanded = !_expanded)
            : null,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(28),
          topRight: Radius.circular(28),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: widget.coverUrl != null
                        ? Image.network(
                            widget.coverUrl!,
                            width: 56,
                            height: 56,
                            cacheWidth:
                                (56 * MediaQuery.devicePixelRatioOf(context))
                                    .ceil(),
                            cacheHeight:
                                (56 * MediaQuery.devicePixelRatioOf(context))
                                    .ceil(),
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                Container(
                                  width: 56,
                                  height: 56,
                                  color: colorScheme.surfaceContainerHighest,
                                  child: Icon(
                                    Icons.music_note,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                          )
                        : Container(
                            width: 56,
                            height: 56,
                            color: colorScheme.surfaceContainerHighest,
                            child: Icon(
                              Icons.music_note,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final titleStyle = Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600);
                        final titleLayout = (
                          constraints.maxWidth,
                          titleStyle,
                          MediaQuery.textScalerOf(context),
                          Directionality.of(context),
                          Localizations.maybeLocaleOf(context),
                        );
                        if (_titleLayout != titleLayout) {
                          _titleLayout = titleLayout;
                          final painter = TextPainter(
                            text: TextSpan(
                              text: widget.trackName,
                              style: titleStyle,
                            ),
                            maxLines: 1,
                            textScaler: titleLayout.$3,
                            textDirection: titleLayout.$4,
                            locale: titleLayout.$5,
                          )..layout(maxWidth: constraints.maxWidth);
                          _titleOverflows = painter.didExceedMaxLines;
                          painter.dispose();
                        }
                        if (_isOverflowing != _titleOverflows) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && _isOverflowing != _titleOverflows) {
                              setState(() => _isOverflowing = _titleOverflows);
                            }
                          });
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.trackName,
                              style: titleStyle,
                              maxLines: _expanded ? 10 : 1,
                              overflow: _expanded
                                  ? TextOverflow.visible
                                  : TextOverflow.ellipsis,
                            ),
                            if (widget.artistName != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                widget.artistName!,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                maxLines: _expanded ? 3 : 1,
                                overflow: _expanded
                                    ? TextOverflow.visible
                                    : TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                  if (_isOverflowing || _expanded)
                    Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      color: colorScheme.onSurfaceVariant,
                      size: 20,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant _TrackInfoHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackName != widget.trackName) {
      _titleLayout = null;
      _expanded = false;
    }
  }
}
