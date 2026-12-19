import 'dart:convert';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoColors, CupertinoIcons;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:share_plus/share_plus.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart'
    show DesktopSheetButtons, DesktopSlider, DesktopValueLabel;
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_level_slider.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/slider_value_header.dart';

part 'equalizer_widgets.dart';
part 'equalizer_curve.dart';
part 'equalizer_filters.dart';
part 'equalizer_desktop.dart';

class EqualizerScreen extends ConsumerStatefulWidget {
  const EqualizerScreen({super.key});

  @override
  ConsumerState<EqualizerScreen> createState() => _EqualizerScreenState();
}

enum _PresetAction { manage, import, export, exportFilters }

final _selectedEqualizerPresetProvider = Provider<EqualizerPreset?>(
  (ref) => _matchingPreset(ref.watch(equalizerProvider)),
);

class _EqualizerScreenState extends ConsumerState<EqualizerScreen> {
  bool _busy = false;

  void _message(String message) =>
      showAppSnackBar(context, content: Text(message));

  Future<void> _savePreset() async {
    final name = await showAppDialog<String>(
      context: context,
      builder: (context) => const _PresetNameDialog(),
    );
    if (!mounted || name == null) return;
    // A taken name replaces that preset, so it asks first.
    if (ref.read(equalizerProvider).presets.any((p) => p.name == name)) {
      final replace = await showAppConfirmDialog(
        context,
        title: context.l10n.equalizerReplacePresetTitle(name),
        message: context.l10n.equalizerReplacePresetMessage,
        confirmLabel: context.l10n.equalizerReplacePreset,
      );
      if (!mounted || !replace) return;
    }
    try {
      ref.read(equalizerProvider.notifier).savePreset(name);
      _message(context.l10n.equalizerSaved);
    } on EqualizerPresetLimit {
      _message(
        context.l10n.equalizerPresetLimit(EqualizerController.maxPresets),
      );
    } on FormatException catch (error) {
      _message(error.message);
    }
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json', 'txt'],
      );
      if (file == null) return;
      if ((await file.length() ?? 65537) > 65536) throw const FormatException();
      final source = utf8.decode(await file.readAsBytes());
      if (!mounted) return;
      final skipped = ref.read(equalizerProvider.notifier).importFile(source);
      _message(
        skipped != 0
            ? context.l10n.equalizerImportSkipped(skipped)
            : EqualizerController.isPresetFile(source)
            ? context.l10n.equalizerSaved
            : context.l10n.equalizerFiltersImported,
      );
    } on EqualizerPresetLimit {
      if (mounted) {
        _message(
          context.l10n.equalizerPresetLimit(EqualizerController.maxPresets),
        );
      }
    } catch (_) {
      if (mounted) _message(context.l10n.equalizerImportInvalid);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Shares the app's own preset file, or with [filters] the plain text
  /// list of the parametric filters that other tools read.
  Future<void> _export({bool filters = false}) async {
    final notifier = ref.read(equalizerProvider.notifier);
    // The file carries the preset's own name, as the overview shows it.
    final source = filters
        ? notifier.exportFilters()
        : notifier.exportPreset(
            ref.read(_selectedEqualizerPresetProvider)?.name ??
                context.l10n.equalizerCustom,
          );
    final box = context.findRenderObject() as RenderBox?;
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(source)),
              mimeType: filters ? 'text/plain' : 'application/json',
            ),
          ],
          fileNameOverrides: [
            filters ? 'mornye-filters.txt' : 'mornye-equalizer.json',
          ],
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (error) {
      if (mounted) _message(context.l10n.snackbarError(error.toString()));
    }
  }

  Future<void> _presets() => showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    title: context.l10n.equalizerPresets,
    maxHeightFactor: 0.85,
    builder: (sheetContext) => Consumer(
      builder: (context, ref, _) {
        final state = ref.watch(equalizerProvider);
        final selected = _matchingPreset(state);
        final mornye = context.isMornye;
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSheetOptions(
                children: [
                  for (final preset in [
                    ...EqualizerPreset.builtIn,
                    ...state.presets,
                  ])
                    AppSheetOption(
                      title: Text(preset.name),
                      selected: preset == selected,
                      // iOS lists mark the choice with a trailing checkmark.
                      leading: mornye
                          ? null
                          : preset == selected
                          ? const AppIcon(Icons.check)
                          : const AppIcon(Icons.graphic_eq),
                      trailing:
                          (mornye && preset == selected) ||
                              state.presets.contains(preset)
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (mornye && preset == selected)
                                  AppIcon(
                                    Icons.check,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                                if (state.presets.contains(preset))
                                  IconButton(
                                    tooltip: context.l10n.equalizerDeletePreset,
                                    icon: const AppIcon(Icons.delete_outline),
                                    onPressed: () async {
                                      final delete = await showAppConfirmDialog(
                                        context,
                                        title: context.l10n
                                            .equalizerDeletePresetTitle(
                                              preset.name,
                                            ),
                                        confirmLabel: context.l10n.dialogDelete,
                                        destructive: true,
                                      );
                                      if (!delete) return;
                                      ref
                                          .read(equalizerProvider.notifier)
                                          .deletePreset(preset.name);
                                    },
                                  ),
                              ],
                            )
                          : null,
                      onTap: () {
                        ref
                            .read(equalizerProvider.notifier)
                            .applyPreset(preset);
                        Navigator.pop(sheetContext);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    ),
  );

  Future<void> _reset() async {
    final accepted = await showAppDialog<bool>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: Text(context.l10n.equalizerResetTitle),
        content: Text(context.l10n.equalizerResetDescription),
        actions: [
          AppDialogAction(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.dialogCancel),
          ),
          AppDialogAction(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.libraryFilterReset),
          ),
        ],
      ),
    );
    if (mounted && accepted == true) {
      final current = ref.read(equalizerProvider).settings;
      ref
          .read(equalizerProvider.notifier)
          .update(
            EqualizerSettings(
              enabled: current.enabled,
              parametric: current.parametric,
            ),
          );
    }
  }

  @override
  Widget build(BuildContext context) => context.isMornye && isDesktopPlatform
      ? _buildDesktop(context)
      : MornyeSettingsTheme(
          // Reached from Playback and Now Playing alike, so the page brings
          // its own inset grouped surfaces in Mornye.
          child: Builder(builder: _buildPage),
        );

  /// Mornye on a computer: a compact utility layout on the window background,
  /// with an On checkbox, a preset pop-up and thin faders.
  Widget _buildDesktop(BuildContext context) {
    final settings = ref.watch(
      equalizerProvider.select(
        (state) => (
          enabled: state.settings.enabled,
          parametric: state.settings.parametric,
          autoHeadroom: state.settings.autoHeadroom,
          limiter: state.settings.limiter,
          compressor: state.settings.compressor,
          error: state.error,
        ),
      ),
    );
    final notifier = ref.read(equalizerProvider.notifier);
    final l10n = context.l10n;
    EqualizerSettings current() => ref.read(equalizerProvider).settings;
    final edge = wideListInset(context) + desktopPageEdge;
    Widget toggle(
      String title,
      String note,
      bool value,
      EqualizerSettings Function(bool value) change,
    ) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: DesktopCheckRow(
        title: title,
        note: note,
        value: value,
        onChanged: (value) => notifier.update(change(value)),
      ),
    );
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.equalizerTitle),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(edge, 12, edge, 48),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: _desktopEqualizerWidth,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: DesktopCheckRow(
                              title: l10n.equalizerEnable,
                              titleTrailing: const BetaBadge(),
                              value: settings.enabled,
                              onChanged: (value) => notifier.update(
                                current().copyWith(enabled: value),
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          _DesktopPresetPullDown(
                            onSave: _savePreset,
                            onManage: _presets,
                            onImport: _busy ? null : _import,
                            onExport: _export,
                            onExportFilters: settings.parametric
                                ? () => _export(filters: true)
                                : null,
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          start: 23,
                          top: 2,
                        ),
                        child: Text(
                          l10n.equalizerBypass,
                          style: _desktopNoteStyle(context),
                        ),
                      ),
                      ValueListenableBuilder<String?>(
                        valueListenable: playbackEqualizerError,
                        builder: (context, error, _) {
                          final message = error ?? settings.error;
                          if (message == null) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: 23,
                              top: 6,
                            ),
                            child: Text(
                              message,
                              style: _desktopNoteStyle(context).copyWith(
                                fontSize: 12,
                                color: CupertinoColors.systemRed.resolveFrom(
                                  context,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 20),
                      const _DesktopCurve(),
                      _DesktopHeading(
                        title: settings.parametric
                            ? l10n.equalizerFilters
                            : l10n.equalizerBands,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 12,
                          children: [
                            if (!settings.parametric) const _DesktopBandCount(),
                            const _ModePicker(),
                          ],
                        ),
                      ),
                      if (settings.parametric)
                        const _FilterList()
                      else
                        const _BandEditor(),
                      const _EngineNotice(),
                      _DesktopHeading(title: l10n.equalizerTone),
                      _SliderTile(
                        title: l10n.equalizerPreamp,
                        control: _ToneControl.preamp,
                        min: -24,
                        max: 12,
                        step: 0.5,
                        unit: 'dB',
                      ),
                      if (!settings.parametric) ...[
                        _SliderTile(
                          title: l10n.equalizerBass,
                          control: _ToneControl.bass,
                          min: -12,
                          max: 12,
                          step: 0.5,
                          unit: 'dB',
                          centered: true,
                        ),
                        _SliderTile(
                          title: l10n.equalizerTreble,
                          control: _ToneControl.treble,
                          min: -12,
                          max: 12,
                          step: 0.5,
                          unit: 'dB',
                          centered: true,
                        ),
                      ],
                      _SliderTile(
                        title: l10n.equalizerBalance,
                        control: _ToneControl.balance,
                        min: -100,
                        max: 100,
                        step: 1,
                        unit: '%',
                        centered: true,
                      ),
                      _DesktopHeading(title: l10n.equalizerDynamics),
                      toggle(
                        l10n.equalizerHeadroom,
                        l10n.equalizerHeadroomDescription,
                        settings.autoHeadroom,
                        (v) => current().copyWith(autoHeadroom: v),
                      ),
                      toggle(
                        l10n.equalizerLimiter,
                        l10n.equalizerLimiterDescription,
                        settings.limiter,
                        (v) => current().copyWith(limiter: v),
                      ),
                      toggle(
                        l10n.equalizerCompressor,
                        l10n.equalizerCompressorDescription,
                        settings.compressor,
                        (v) => current().copyWith(compressor: v),
                      ),
                      if (settings.compressor) ...[
                        _SliderTile(
                          title: l10n.equalizerThreshold,
                          indented: true,
                          control: _ToneControl.threshold,
                          min: -60,
                          max: 0,
                          step: 0.5,
                          unit: 'dB',
                        ),
                        _SliderTile(
                          title: l10n.equalizerRatio,
                          indented: true,
                          control: _ToneControl.ratio,
                          min: 1,
                          max: 20,
                          step: 0.5,
                          unit: ':1',
                          signed: false,
                        ),
                        _SliderTile(
                          title: l10n.equalizerAttack,
                          indented: true,
                          control: _ToneControl.attack,
                          min: 1,
                          max: 100,
                          step: 1,
                          unit: 'ms',
                          signed: false,
                        ),
                        _SliderTile(
                          title: l10n.equalizerRelease,
                          indented: true,
                          control: _ToneControl.release,
                          min: 20,
                          max: 1000,
                          step: 10,
                          unit: 'ms',
                          signed: false,
                        ),
                      ],
                      const SizedBox(height: 28),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: DesktopTextAction(
                          label: l10n.libraryFilterReset,
                          color: CupertinoColors.systemRed.resolveFrom(context),
                          onPressed: _reset,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPage(BuildContext context) {
    final settings = ref.watch(
      equalizerProvider.select(
        (state) => (
          enabled: state.settings.enabled,
          parametric: state.settings.parametric,
          autoHeadroom: state.settings.autoHeadroom,
          limiter: state.settings.limiter,
          compressor: state.settings.compressor,
          error: state.error,
        ),
      ),
    );
    final notifier = ref.read(equalizerProvider.notifier);
    final l10n = context.l10n;
    final mornye = context.isMornye;
    // The desktop form's group lines already part the groups.
    final groupGap = MornyeSettingsForm.of(context) ? 0.0 : 28.0;
    void update(EqualizerSettings next) => notifier.update(next);
    void setEnabled(bool v) =>
        update(ref.read(equalizerProvider).settings.copyWith(enabled: v));
    Widget section(Widget child) => SliverToBoxAdapter(child: child);
    final error = section(
      ValueListenableBuilder<String?>(
        valueListenable: playbackEqualizerError,
        builder: (context, error, _) {
          final message = error ?? settings.error;
          return message == null
              ? const SizedBox.shrink()
              : SettingsInfoCard(
                  message: message,
                  icon: Icons.error_outline,
                  tone: SettingsInfoTone.error,
                );
        },
      ),
    );
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.equalizerTitle),
          if (mornye) ...[
            // iOS order: the master switch, its footnote, then the response.
            section(
              SettingsGroup(
                children: [
                  SettingsSwitchItem(
                    icon: Icons.graphic_eq,
                    title: l10n.equalizerEnable,
                    titleTrailing: const BetaBadge(),
                    value: settings.enabled,
                    onChanged: setEnabled,
                    showDivider: false,
                  ),
                ],
              ),
            ),
            section(_Footnote(l10n.equalizerBypass)),
            error,
            section(SettingsGroup(children: [const _EqualizerOverview()])),
            // The value cell names the group, so it needs no header.
            SliverToBoxAdapter(child: SizedBox(height: groupGap)),
            section(
              SettingsGroup(
                children: [
                  if (MornyeSettingsForm.of(context))
                    _FormPresetRow(onManage: _presets)
                  else
                    SettingsItem(
                      title: l10n.equalizerPresets,
                      trailing: Consumer(
                        builder: (context, ref, _) => _DetailValue(
                          ref.watch(_selectedEqualizerPresetProvider)?.name ??
                              context.l10n.equalizerCustom,
                        ),
                      ),
                      onTap: _presets,
                    ),
                  _ActionRow(
                    label: l10n.equalizerSavePreset,
                    onTap: _savePreset,
                  ),
                  _ActionRow(
                    label: l10n.equalizerImport,
                    onTap: _busy ? null : _import,
                  ),
                  _ActionRow(
                    label: l10n.equalizerExport,
                    onTap: _export,
                    last: !settings.parametric,
                  ),
                  if (settings.parametric)
                    _ActionRow(
                      label: l10n.equalizerExportFilters,
                      onTap: () => _export(filters: true),
                      last: true,
                    ),
                ],
              ),
            ),
          ] else ...[
            section(
              SettingsGroup(
                children: [_EqualizerOverview(onEnabledChanged: setEnabled)],
              ),
            ),
            error,
            section(
              SettingsInfoCard(
                message: l10n.equalizerBypass,
                icon: Icons.info_outline,
              ),
            ),
            section(SettingsSectionHeader(title: l10n.equalizerPresets)),
            section(
              _PresetBar(
                busy: _busy,
                onApply: notifier.applyPreset,
                onSave: _savePreset,
                onReset: _reset,
                onAction: (action) => switch (action) {
                  _PresetAction.manage => _presets(),
                  _PresetAction.import => _import(),
                  _PresetAction.export => _export(),
                  _PresetAction.exportFilters => _export(filters: true),
                },
              ),
            ),
          ],
          section(
            SettingsSectionHeader(
              title: settings.parametric
                  ? l10n.equalizerFilters
                  : l10n.equalizerBands,
            ),
          ),
          section(
            SettingsGroup(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _ModePicker(),
                    if (settings.parametric)
                      const _FilterList()
                    else
                      const _BandEditor(),
                  ],
                ),
              ],
            ),
          ),
          section(const _EngineNotice()),
          section(SettingsSectionHeader(title: l10n.equalizerTone)),
          section(
            SettingsGroup(
              connected: true,
              children: [
                _SliderTile(
                  icon: Icons.volume_up_outlined,
                  title: l10n.equalizerPreamp,
                  control: _ToneControl.preamp,
                  min: -24,
                  max: 12,
                  step: 0.5,
                  unit: 'dB',
                ),
                // Bass and treble belong to the bands; a shelf filter is
                // the parametric way to the same.
                if (!settings.parametric) ...[
                  _SliderTile(
                    icon: Icons.speaker_outlined,
                    title: l10n.equalizerBass,
                    control: _ToneControl.bass,
                    min: -12,
                    max: 12,
                    step: 0.5,
                    unit: 'dB',
                    centered: true,
                  ),
                  _SliderTile(
                    icon: Icons.music_note_outlined,
                    title: l10n.equalizerTreble,
                    control: _ToneControl.treble,
                    min: -12,
                    max: 12,
                    step: 0.5,
                    unit: 'dB',
                    centered: true,
                  ),
                ],
                _SliderTile(
                  icon: Icons.surround_sound_outlined,
                  title: l10n.equalizerBalance,
                  control: _ToneControl.balance,
                  min: -100,
                  max: 100,
                  step: 1,
                  unit: '%',
                  centered: true,
                  last: true,
                ),
              ],
            ),
          ),
          section(SettingsSectionHeader(title: l10n.equalizerDynamics)),
          section(
            SettingsGroup(
              connected: true,
              children: [
                SettingsSwitchItem(
                  icon: Icons.vertical_align_bottom,
                  title: l10n.equalizerHeadroom,
                  subtitle: l10n.equalizerHeadroomDescription,
                  value: settings.autoHeadroom,
                  onChanged: (v) => update(
                    ref
                        .read(equalizerProvider)
                        .settings
                        .copyWith(autoHeadroom: v),
                  ),
                ),
                SettingsSwitchItem(
                  icon: Icons.health_and_safety_outlined,
                  title: l10n.equalizerLimiter,
                  subtitle: l10n.equalizerLimiterDescription,
                  value: settings.limiter,
                  onChanged: (v) => update(
                    ref.read(equalizerProvider).settings.copyWith(limiter: v),
                  ),
                ),
                SettingsSwitchItem(
                  icon: Icons.compress,
                  title: l10n.equalizerCompressor,
                  subtitle: l10n.equalizerCompressorDescription,
                  value: settings.compressor,
                  onChanged: (v) => update(
                    ref
                        .read(equalizerProvider)
                        .settings
                        .copyWith(compressor: v),
                  ),
                  showDivider: settings.compressor,
                ),
                if (settings.compressor) ...[
                  _SliderTile(
                    title: l10n.equalizerThreshold,
                    indented: true,
                    control: _ToneControl.threshold,
                    min: -60,
                    max: 0,
                    step: 0.5,
                    unit: 'dB',
                  ),
                  _SliderTile(
                    title: l10n.equalizerRatio,
                    indented: true,
                    control: _ToneControl.ratio,
                    min: 1,
                    max: 20,
                    step: 0.5,
                    unit: ':1',
                    signed: false,
                  ),
                  _SliderTile(
                    title: l10n.equalizerAttack,
                    indented: true,
                    control: _ToneControl.attack,
                    min: 1,
                    max: 100,
                    step: 1,
                    unit: 'ms',
                    signed: false,
                  ),
                  _SliderTile(
                    title: l10n.equalizerRelease,
                    indented: true,
                    control: _ToneControl.release,
                    min: 20,
                    max: 1000,
                    step: 10,
                    unit: 'ms',
                    signed: false,
                    last: true,
                  ),
                ],
              ],
            ),
          ),
          if (mornye) ...[
            // iOS keeps a destructive command in its own group at the end.
            SliverToBoxAdapter(child: SizedBox(height: groupGap)),
            section(
              SettingsGroup(
                children: [
                  _ActionRow(
                    label: l10n.libraryFilterReset,
                    onTap: _reset,
                    destructive: true,
                    last: true,
                  ),
                ],
              ),
            ),
          ],
          const SliverPadding(
            padding: EdgeInsets.only(bottom: 40),
            sliver: NavBarSliverSpacer(),
          ),
        ],
      ),
    );
  }
}

EqualizerPreset? _matchingPreset(EqualizerState state) {
  bool same(double left, double right) =>
      left == right && (left != 0 || left.isNegative == right.isNegative);
  final current = state.settings;
  for (final preset in [...EqualizerPreset.builtIn, ...state.presets]) {
    final tone = preset.settings;
    if (current.parametric != tone.parametric) continue;
    if (current.parametric) {
      if (same(current.preamp, tone.preamp) &&
          listEquals(current.filters, tone.filters)) {
        return preset;
      }
      continue;
    }
    if (same(current.preamp, tone.preamp) &&
        same(current.bass, tone.bass) &&
        same(current.treble, tone.treble) &&
        current.gains.length == tone.gains.length &&
        Iterable<int>.generate(
          current.gains.length,
        ).every((i) => same(current.gains[i], tone.gains[i]))) {
      return preset;
    }
  }
  return null;
}
