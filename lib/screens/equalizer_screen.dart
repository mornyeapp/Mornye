import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoColors, CupertinoIcons;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/headphone_correction.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/equalizer/equalizer_line.dart';
import 'package:mornye/screens/equalizer/headphones_sheet.dart';
import 'package:mornye/screens/equalizer/sound_shape.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/services/music_playback_deck.dart'
    show UsbAudioStatus, usbAudioStatus;
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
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
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/lyrics_size_setting.dart'
    show lyricsOutputIcon, lyricsOutputLabel;
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_level_slider.dart';
import 'package:mornye/widgets/paged_sheet.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/slider_hold.dart' show SliderHoldScope;
import 'package:mornye/widgets/slider_value_header.dart';
import 'package:mornye/widgets/song_menu/menu_kind.dart' show MenuKind;
import 'package:mornye/widgets/text_prompt_page.dart';
import 'package:mornye/widgets/track_card.dart'
    show CurrentTrackArtworkTheme, RowChevron;
import 'package:mornye/widgets/up_next/song_face.dart' show songShapeOf;

part 'equalizer_widgets.dart';
part 'equalizer_curve.dart';
part 'equalizer_filters.dart';
part 'equalizer_desktop.dart';
part 'equalizer_outputs.dart';
part 'equalizer/shape_page.dart';

class EqualizerScreen extends ConsumerStatefulWidget {
  const EqualizerScreen({super.key});

  @override
  ConsumerState<EqualizerScreen> createState() => _EqualizerScreenState();
}

enum _PresetAction { manage, import, export, exportFilters }

String? _storageError(AppLocalizations l10n, EqualizerStorageError? error) =>
    switch (error) {
      null => null,
      EqualizerStorageError.read => l10n.equalizerReadFailed,
      EqualizerStorageError.save => l10n.equalizerSaveFailed,
    };

final _selectedEqualizerPresetProvider = Provider<EqualizerPreset?>((ref) {
  final state = ref.watch(equalizerProvider);
  return _matchingPreset(state.settings, state.presets);
});

/// The gain in front of the equalizer, with room for the headphones too.
final _inputGainProvider = equalizerProvider.select(
  (state) => state.playing.inputGain,
);

// Each slider watches its own value. A drag should leave both page layouts
// alone unless the visible controls or the storage error change.
final _pageSettings = equalizerProvider.select(
  (state) => (
    enabled: state.settings.enabled,
    parametric: state.settings.parametric,
    autoHeadroom: state.settings.autoHeadroom,
    limiter: state.settings.limiter,
    compressor: state.settings.compressor,
    error: state.error,
  ),
);

class _EqualizerScreenState extends ConsumerState<EqualizerScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // The output may have changed without a device coming or going.
    unawaited(LyricsOutputWatcher.instance.refresh());
  }

  void _message(String message) =>
      showAppSnackBar(context, content: Text(message));

  Future<void> _savePreset() async {
    final name = await SheetFlow.run<String?>(context, _askPresetName);
    if (!mounted || name == null) return;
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

  Future<String?> _askPresetName(SheetFlow flow) async {
    final l10n = context.l10n;
    final ask = flow.step<String>(
      (_) => TextPromptPage(
        title: l10n.equalizerSavePreset,
        hint: l10n.equalizerPresetName,
        maxLength: 80,
        confirmLabel: l10n.dialogSave,
      ),
      otherwise: () => showAppDialog<String>(
        context: context,
        builder: (_) => const _PresetNameDialog(),
      ),
    );
    while (true) {
      final name = await ask.ask();
      if (name == null || !mounted) return null;
      if (name.isEmpty) continue;
      if (!ref.read(equalizerProvider).presets.any((p) => p.name == name)) {
        return name;
      }
      // A taken name replaces that preset, so it asks first. Back from the
      // question leads to the name.
      final replace = await flow
          .question(
            title: l10n.equalizerReplacePresetTitle(name),
            message: l10n.equalizerReplacePresetMessage,
            confirmLabel: l10n.equalizerReplacePreset,
          )
          .ask();
      if (replace != null) return replace ? name : null;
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

  /// Shares the app's own preset file, or saves it on a computer; with
  /// [filters] the plain text list of the parametric filters that other
  /// tools read.
  Future<void> _export({bool filters = false}) async {
    final notifier = ref.read(equalizerProvider.notifier);
    // The file carries the preset's own name, as the overview shows it.
    final source = filters
        ? notifier.exportFilters()
        : notifier.exportPreset(
            ref.read(_selectedEqualizerPresetProvider)?.name ??
                context.l10n.equalizerCustom,
          );
    final bytes = Uint8List.fromList(utf8.encode(source));
    final fileName = filters ? 'mornye-filters.txt' : 'mornye-equalizer.json';
    final mimeType = filters ? 'text/plain' : 'application/json';
    final box = context.findRenderObject() as RenderBox?;
    try {
      if (isDesktopPlatform) {
        await FilePicker.saveFile(
          fileName: fileName,
          bytes: bytes,
          mimeType: mimeType,
        );
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: mimeType)],
          fileNameOverrides: [fileName],
          sharePositionOrigin: box == null
              ? null
              : AdaptiveUiScale.windowRectOf(context, box),
        ),
      );
    } catch (error) {
      if (mounted) {
        _message(context.l10n.snackbarError(context.friendlyError(error)));
      }
    }
  }

  Future<void> _presets() => showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    title: context.l10n.equalizerPresets,
    maxHeightFactor: 0.85,
    builder: (sheetContext) => const _PresetSheet(),
  );

  Future<void> _reset() async {
    final accepted = await showAppConfirmDialog(
      context,
      title: context.l10n.equalizerResetTitle,
      message: context.l10n.equalizerResetDescription,
      confirmLabel: context.l10n.libraryFilterReset,
      filled: false,
    );
    if (mounted && accepted) {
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
  Widget build(BuildContext context) => _desktopEqualizer(context)
      ? _buildDesktop(context)
      : materialRefreshedLayout(context)
      ? CurrentTrackArtworkTheme(
          current: true,
          child: _ShapePage(
            busy: _busy,
            onSave: _savePreset,
            onImport: _import,
            onExport: _export,
            onExportFilters: () => _export(filters: true),
            onReset: _reset,
          ),
        )
      : MornyeSettingsTheme(
          // Reached from Playback and Now Playing alike, so the page brings
          // its own inset grouped surfaces in Mornye.
          child: Builder(builder: _buildPage),
        );

  /// Mornye on a computer: a compact utility layout on the window background,
  /// with an On checkbox, a preset pop-up and thin faders.
  Widget _buildDesktop(BuildContext context) {
    final settings = ref.watch(_pageSettings);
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
                          final message = error != null
                              ? l10n.errorMessage(error)
                              : _storageError(l10n, settings.error);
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
                      const _DesktopHeadphones(),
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
                      ..._toneSliders(l10n, parametric: settings.parametric),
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
                      if (settings.compressor) ..._compressorSliders(l10n),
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
    final settings = ref.watch(_pageSettings);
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
          final message = error != null
              ? l10n.errorMessage(error)
              : _storageError(l10n, settings.error);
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
            section(_OutputScope(gap: groupGap)),
            section(_HeadphonesRow(gap: groupGap)),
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
            section(_OutputScope(gap: groupGap)),
            section(_HeadphonesRow(gap: groupGap)),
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
              children: _toneSliders(l10n, parametric: settings.parametric),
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
                if (settings.compressor) ..._compressorSliders(l10n),
              ],
            ),
          ),
          section(const _OutputList()),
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

/// The built-in or [saved] preset [current] sounds like, if any.
EqualizerPreset? _matchingPreset(
  EqualizerSettings current,
  List<EqualizerPreset> saved,
) {
  bool same(double left, double right) =>
      left == right && (left != 0 || left.isNegative == right.isNegative);
  for (final (i, preset) in [...EqualizerPreset.builtIn, ...saved].indexed) {
    var tone = preset.settings;
    // The app's presets take the listener's number of bands.
    if (i < EqualizerPreset.builtIn.length &&
        !current.parametric &&
        !tone.parametric) {
      tone = tone.withBandCount(current.gains.length);
    }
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
