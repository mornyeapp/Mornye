import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopCheckRow;
import 'package:mornye/widgets/settings_form.dart'
    show SettingsFormSegments, SettingsFormSlider;
import 'package:mornye/widgets/settings_form_choice.dart'
    show SettingsFormPopUp;
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/slider_hold.dart' show SliderHoldScope;
import 'package:mornye/widgets/slider_value_header.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/audio_conversion_utils.dart';
import 'package:mornye/utils/conversion_size.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/convert_size_bars.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart';

/// What a [BatchConvertSheet] was set to.
class BatchConvertChoice {
  const BatchConvertChoice({
    required this.format,
    required this.bitrate,
    required this.quality,
    required this.processing,
    required this.keepOriginal,
  });

  final String format;
  final String bitrate;
  final LosslessConversionQuality quality;
  final LosslessConversionProcessing processing;
  final bool keepOriginal;
}

/// The conversion options as a step of [flow], a sheet of its own over
/// [context] where there are no pages.
SheetStep<BatchConvertChoice> batchConvertStep(
  SheetFlow flow,
  BuildContext context, {
  required List<String> formats,
  required String title,
  String? subtitle,
  String? confirmLabel,
  String Function(
    String format,
    String bitrate,
    bool isLosslessTarget,
    LosslessConversionQuality losslessQuality,
  )?
  confirmLabelBuilder,
  bool sourceIsLossless = true,
  int? sourceBitDepth,
  int? sourceSampleRate,
  List<ConversionSource>? sources,
}) {
  Widget page(BuildContext sheetContext) => BatchConvertSheet(
    formats: formats,
    title: title,
    subtitle: subtitle,
    confirmLabel: confirmLabel,
    confirmLabelBuilder: confirmLabelBuilder,
    sourceIsLossless: sourceIsLossless,
    sourceBitDepth: sourceBitDepth,
    sourceSampleRate: sourceSampleRate,
    sources: sources,
    onConvert: (format, bitrate, quality, processing, keepOriginal) =>
        SheetFlow.answer(
          sheetContext,
          BatchConvertChoice(
            format: format,
            bitrate: bitrate,
            quality: quality,
            processing: processing,
            keepOriginal: keepOriginal,
          ),
        ),
  );
  return flow.step(
    page,
    otherwise: () => showAppModalBottomSheet<BatchConvertChoice>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      // The sheet draws its own glass.
      mornyeGlass: false,
      builder: page,
    ),
  );
}

/// Conversion options shared by the queue, album and single-track sheets.
class BatchConvertSheet extends StatefulWidget {
  final List<String> formats;
  final String title;
  final String? subtitle;
  final String? confirmLabel;
  final String Function(
    String format,
    String bitrate,
    bool isLosslessTarget,
    LosslessConversionQuality losslessQuality,
  )?
  confirmLabelBuilder;
  final bool sourceIsLossless;
  final int? sourceBitDepth;
  final int? sourceSampleRate;

  /// The files, to show how large they get. Null leaves the sizes out.
  final List<ConversionSource>? sources;
  final void Function(
    String format,
    String bitrate,
    LosslessConversionQuality losslessQuality,
    LosslessConversionProcessing losslessProcessing,
    bool keepOriginal,
  )
  onConvert;

  const BatchConvertSheet({
    super.key,
    required this.formats,
    required this.title,
    required this.onConvert,
    this.confirmLabel,
    this.confirmLabelBuilder,
    this.sourceIsLossless = true,
    this.subtitle,
    this.sourceBitDepth,
    this.sourceSampleRate,
    this.sources,
  });

  @override
  State<BatchConvertSheet> createState() => _BatchConvertSheetState();
}

class _BatchConvertSheetState extends State<BatchConvertSheet> {
  static const _bitrates = ['128k', '160k', '192k', '256k', '320k'];

  late String _selectedFormat;
  late bool _isLosslessTarget;
  late String _selectedBitrate;
  int? _selectedMaxBitDepth;
  int? _selectedMaxSampleRate;
  String _selectedDither = 'auto';
  bool _smartDitherHighPass = false;
  String _selectedResampler = 'swr';

  /// Null while the resampler's default level stands.
  String? _selectedResamplerQuality;
  bool _keepOriginal = false;

  String _defaultBitrateForFormat(String format) {
    if (format == 'Opus') return '128k';
    if (format == 'AAC') return '256k';
    return '320k';
  }

  @override
  void initState() {
    super.initState();
    _selectedFormat = widget.formats.first;
    _isLosslessTarget = isLosslessConversionTarget(_selectedFormat);
    _selectedBitrate = _isLosslessTarget
        ? '320k'
        : _defaultBitrateForFormat(_selectedFormat);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final labels = context.l10n.losslessConversionLabels;
    final bitDepthOptions = availableLosslessBitDepthOptions(
      widget.sourceBitDepth,
    );
    final inMenu = SheetPageScope.innerOf(context) != null;
    final sampleRateOptions = availableLosslessSampleRateOptions(
      widget.sourceSampleRate,
    );

    final options = <Widget>[
      _choiceSection(
        cs,
        context.l10n.trackConvertTargetFormat,
        values: widget.formats,
        labelOf: (format) => format,
        selected: _selectedFormat,
        onSelect: _selectFormat,
      ),

      if (!_isLosslessTarget)
        _choiceSection(
          cs,
          context.l10n.trackConvertBitrate,
          values: _bitrates,
          labelOf: (br) => br,
          selected: _selectedBitrate,
          onSelect: (br) => _selectedBitrate = br,
        ),

      if (_isLosslessTarget && bitDepthOptions.isNotEmpty)
        _choiceSection<int?>(
          cs,
          context.l10n.audioAnalysisBitDepth,
          values: [null, ...bitDepthOptions],
          labelOf: (depth) =>
              losslessBitDepthLabel(depth, originalLabel: labels.original),
          selected: _selectedMaxBitDepth,
          onSelect: (depth) {
            _selectedMaxBitDepth = depth;
            if (depth == null) _selectedDither = 'auto';
          },
        ),

      if (_isLosslessTarget && sampleRateOptions.isNotEmpty)
        _choiceSection<int?>(
          cs,
          context.l10n.audioAnalysisSampleRate,
          values: [null, ...sampleRateOptions],
          labelOf: (rate) =>
              losslessSampleRateLabel(rate, originalLabel: labels.original),
          selected: _selectedMaxSampleRate,
          onSelect: (rate) {
            _selectedMaxSampleRate = rate;
            if (rate == null) {
              _selectedResampler = 'swr';
              _selectedResamplerQuality = null;
            }
          },
        ),

      if (_isLosslessTarget && _selectedMaxBitDepth != null)
        _choiceSection(
          cs,
          context.l10n.trackConvertDithering,
          values: losslessDitherOptions,
          labelOf: context.l10n.losslessDitherOptionLabel,
          selected: _selectedDither,
          onSelect: (mode) => _selectedDither = mode,
          description: _selectedDither == 'auto'
              ? context.l10n.trackConvertDitherSmartDescription
              : null,
          footer: _selectedDither == 'auto' ? _smartDitherType(cs) : null,
        ),

      if (_isLosslessTarget && _selectedMaxSampleRate != null)
        _choiceSection(
          cs,
          context.l10n.trackConvertResampler,
          values: losslessResamplerOptions,
          labelOf: context.l10n.losslessResamplerOptionLabel,
          selected: _selectedResampler,
          onSelect: (mode) {
            if (mode == _selectedResampler) return;
            _selectedResampler = mode;
            // Each resampler has its own levels and default.
            _selectedResamplerQuality = null;
          },
          footer: _resamplerQuality(cs),
        ),
    ];
    final note = _selectedMaxBitDepth == null && _selectedMaxSampleRate == null
        ? context.l10n.trackConvertLosslessHint
        : context.l10n.trackConvertLosslessOutputWithCap(
            losslessQualityLabel(
              _quality,
              originalLabel: labels.original,
              originalQualityLabel: labels.originalQuality,
            ),
          );
    final showNote = _isLosslessTarget && widget.sourceIsLossless;
    final convertButton = SizedBox(
      width: double.infinity,
      child: AppActionButton(
        onPressed: _convert,
        icon: const Icon(Icons.swap_horiz),
        style: FilledButton.styleFrom(
          padding: EdgeInsets.symmetric(
            vertical: SheetPageFrame.of(context) == SheetPageForm.panel
                ? 10
                : 16,
          ),
        ),
        label: Text(_confirmLabel()),
      ),
    );

    // Isolate viewInsets so keyboard animation frames do not rebuild the
    // conversion option list.
    final sheet = AppScrollableSheet(
      builder: (context, scrollController) => _sheetSurface(
        child: SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppSheetHandle(),
              const SizedBox(height: 18),
              Text(
                widget.title,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
              if (widget.subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  widget.subtitle!,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 20),
              ...options,
              if (showNote)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: context.isMornye
                      ? null
                      : BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                  child: Row(
                    children: [
                      Icon(
                        context.isMornye
                            ? CupertinoIcons.checkmark_seal
                            : Icons.verified,
                        size: 18,
                        color: context.isMornye
                            ? cs.primary
                            : cs.onPrimaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          note,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: context.isMornye
                                    ? cs.primary
                                    : cs.onPrimaryContainer,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),

              _card(
                cs,
                showDivider: false,
                child: AppSwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l10n.trackConvertKeepOriginal),
                  subtitle: Text(
                    context.l10n.trackConvertKeepOriginalDescription,
                  ),
                  value: _keepOriginal,
                  onChanged: (value) => setState(() => _keepOriginal = value),
                ),
              ),

              const SizedBox(height: 8),
              convertButton,
            ],
          ),
        ),
      ),
    );
    // A phone: the shared sheet title, labelled groups, a quiet note and
    // Convert kept at the bottom, in reach, while the options scroll.
    final tokens = context.tokens;
    final phoneSheet = AppScrollableSheet(
      builder: (context, scrollController) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Under a menu's cover the title stays, with the way back.
            if (inMenu) ...[
              const AppSheetHandle(),
              SheetPageHeader(title: widget.title, subtitle: widget.subtitle),
            ],
            Flexible(
              child: SingleChildScrollView(
                controller: scrollController,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!inMenu) const AppSheetHandle(),
                    if (!inMenu)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          tokens.gapXl,
                          tokens.gapLg,
                          tokens.gapXl,
                          widget.subtitle == null ? tokens.gapSm : tokens.gapXs,
                        ),
                        child: Text(
                          widget.title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    if (widget.subtitle case final subtitle? when !inMenu)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: tokens.gapXl),
                        child: Text(
                          subtitle,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                    if (widget.sources case final sources?) _sizes(sources),
                    ...options,
                    if (showNote)
                      Padding(
                        key: const ValueKey('convert-lossless-note'),
                        padding: EdgeInsets.fromLTRB(
                          tokens.gapXl,
                          tokens.gapMd,
                          tokens.gapXl,
                          0,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: tokens.gapSm,
                          children: [
                            Icon(
                              context.adaptiveIcon(Icons.verified_outlined),
                              size: 18,
                              color: cs.onSurfaceVariant,
                            ),
                            Expanded(
                              child: Text(
                                note,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: cs.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      ),
                    SizedBox(height: tokens.gapLg),
                    SettingsGroup(
                      connected: true,
                      children: [
                        SettingsSwitchItem(
                          title: context.l10n.trackConvertKeepOriginal,
                          subtitle:
                              context.l10n.trackConvertKeepOriginalDescription,
                          value: _keepOriginal,
                          onChanged: (value) =>
                              setState(() => _keepOriginal = value),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              // As wide as the boxes, which keep this edge in a panel too.
              padding: EdgeInsets.fromLTRB(16, tokens.gapMd, 16, 16),
              child: convertButton,
            ),
          ],
        ),
      ),
    );
    final desktopSheet = AppScrollableSheet(
      builder: (context, scrollController) => _sheetSurface(
        child: SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.all(20),
          child: _desktopBody(bitDepthOptions, sampleRateOptions),
        ),
      ),
    );
    return Builder(
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: desktopInfoLayout(context)
            ? desktopSheet
            : phoneSheetLayout(context)
            ? phoneSheet
            : sheet,
      ),
    );
  }

  Widget _sizes(List<ConversionSource> sources) {
    var (now, after) = (0, 0);
    for (final source in sources) {
      now += source.bytes;
      after += source.bytesAs(
        _selectedFormat,
        kbps: int.tryParse(_selectedBitrate.replaceAll('k', '')),
        maxBitDepth: _selectedMaxBitDepth,
        maxSampleRate: _selectedMaxSampleRate,
      );
    }
    return ConvertSizeBars(
      now: now,
      after: after,
      target: _isLosslessTarget
          ? _selectedFormat
          : '$_selectedFormat $_selectedBitrate',
    );
  }

  LosslessConversionQuality get _quality => LosslessConversionQuality(
    maxBitDepth: _selectedMaxBitDepth,
    maxSampleRate: _selectedMaxSampleRate,
  );

  String _confirmLabel() =>
      widget.confirmLabelBuilder?.call(
        _selectedFormat,
        _selectedBitrate,
        _isLosslessTarget,
        _quality,
      ) ??
      widget.confirmLabel!;

  void _convert() => widget.onConvert(
    _selectedFormat,
    _selectedBitrate,
    _quality,
    LosslessConversionProcessing(
      dither: _selectedDither,
      resampler: _selectedResampler,
      resamplerQuality: _selectedResamplerQuality,
      highPass: _smartDitherHighPass,
    ),
    _keepOriginal,
  );

  void _selectFormat(String format) {
    _selectedFormat = format;
    _isLosslessTarget = isLosslessConversionTarget(format);
    if (!_isLosslessTarget) {
      _selectedBitrate = _defaultBitrateForFormat(format);
    } else {
      _selectedMaxBitDepth = null;
      _selectedMaxSampleRate = null;
      _selectedDither = 'auto';
      _smartDitherHighPass = false;
      _selectedResampler = 'swr';
      _selectedResamplerQuality = null;
    }
  }

  /// The options as an info window form on a computer: right-aligned 12pt
  /// labels, pop-ups in place of chips and the default button at the end.
  Widget _desktopBody(List<int> bitDepthOptions, List<int> sampleRateOptions) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final labels = l10n.losslessConversionLabels;
    final note = desktopInfoNoteStyle(context);
    Widget field(String? label, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: desktopInfoLabelWidth,
            child: label == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(label, textAlign: TextAlign.end, style: note),
                  ),
          ),
          const SizedBox(width: desktopInfoLabelGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: children,
            ),
          ),
        ],
      ),
    );
    Widget popUp<T>(
      String label, {
      required List<T> values,
      required String Function(T value) labelOf,
      required T selected,
      required void Function(T value) onSelect,
      List<Widget> below = const [],
    }) => field(label, [
      SettingsFormPopUp(
        labels: [for (final value in values) labelOf(value)],
        selectedIndex: values.indexOf(selected),
        semanticLabel: label,
        onChanged: (index) => setState(() => onSelect(values[index])),
      ),
      ...below,
    ]);

    final resamplerLevels = losslessResamplerQualityOptionsFor(
      _selectedResampler,
    );
    final resamplerQuality =
        _selectedResamplerQuality ??
        defaultLosslessResamplerQuality(_selectedResampler);
    final resamplerLabel = l10n.losslessResamplerQualityLabel(resamplerQuality);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.title, style: desktopInfoHeadingStyle(context)),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 4),
          Text(widget.subtitle!, style: note),
        ],
        const SizedBox(height: 16),
        popUp(
          l10n.trackConvertTargetFormat,
          values: widget.formats,
          labelOf: (format) => format,
          selected: _selectedFormat,
          onSelect: _selectFormat,
        ),
        if (!_isLosslessTarget)
          popUp(
            l10n.trackConvertBitrate,
            values: _bitrates,
            labelOf: (br) => br,
            selected: _selectedBitrate,
            onSelect: (br) => _selectedBitrate = br,
          ),
        if (_isLosslessTarget && bitDepthOptions.isNotEmpty)
          popUp<int?>(
            l10n.audioAnalysisBitDepth,
            values: [null, ...bitDepthOptions],
            labelOf: (depth) =>
                losslessBitDepthLabel(depth, originalLabel: labels.original),
            selected: _selectedMaxBitDepth,
            onSelect: (depth) {
              _selectedMaxBitDepth = depth;
              if (depth == null) _selectedDither = 'auto';
            },
          ),
        if (_isLosslessTarget && sampleRateOptions.isNotEmpty)
          popUp<int?>(
            l10n.audioAnalysisSampleRate,
            values: [null, ...sampleRateOptions],
            labelOf: (rate) =>
                losslessSampleRateLabel(rate, originalLabel: labels.original),
            selected: _selectedMaxSampleRate,
            onSelect: (rate) {
              _selectedMaxSampleRate = rate;
              if (rate == null) {
                _selectedResampler = 'swr';
                _selectedResamplerQuality = null;
              }
            },
          ),
        if (_isLosslessTarget && _selectedMaxBitDepth != null) ...[
          popUp(
            l10n.trackConvertDithering,
            values: losslessDitherOptions,
            labelOf: l10n.losslessDitherOptionLabel,
            selected: _selectedDither,
            onSelect: (mode) => _selectedDither = mode,
            below: [
              if (_selectedDither == 'auto')
                Text(l10n.trackConvertDitherSmartDescription, style: note),
            ],
          ),
          if (_selectedDither == 'auto')
            field(l10n.trackConvertDitherSmartType, [
              SettingsFormSegments(
                key: const ValueKey('smart-dither-type'),
                labels: [
                  l10n.trackConvertDitherTriangular,
                  l10n.trackConvertDitherTriangularHp,
                ],
                selectedIndex: _smartDitherHighPass ? 1 : 0,
                onChanged: (index) =>
                    setState(() => _smartDitherHighPass = index == 1),
              ),
              Text(
                _smartDitherHighPass
                    ? l10n.trackConvertDitherHighPassDescription
                    : l10n.trackConvertDitherPlainDescription,
                style: note,
              ),
            ]),
        ],
        if (_isLosslessTarget && _selectedMaxSampleRate != null) ...[
          popUp(
            l10n.trackConvertResampler,
            values: losslessResamplerOptions,
            labelOf: l10n.losslessResamplerOptionLabel,
            selected: _selectedResampler,
            onSelect: (mode) {
              if (mode == _selectedResampler) return;
              _selectedResampler = mode;
              // Each resampler has its own levels and default.
              _selectedResamplerQuality = null;
            },
          ),
          field(l10n.trackConvertResamplerQuality, [
            Row(
              children: [
                SizedBox(
                  width: 220,
                  child: Semantics(
                    label: l10n.trackConvertResamplerQuality,
                    child: SettingsFormSlider(
                      key: const ValueKey('resampler-quality'),
                      value: resamplerLevels
                          .indexOf(resamplerQuality)
                          .toDouble(),
                      max: (resamplerLevels.length - 1).toDouble(),
                      divisions: resamplerLevels.length - 1,
                      semanticFormatterCallback: (value) =>
                          l10n.losslessResamplerQualityLabel(
                            resamplerLevels[value.round()],
                          ),
                      onChanged: (value) => setState(
                        () => _selectedResamplerQuality =
                            resamplerLevels[value.round()],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(resamplerLabel, style: desktopInfoValueStyle(context)),
              ],
            ),
            Text(
              l10n.losslessResamplerQualityDetail(
                _selectedResampler,
                resamplerQuality,
              ),
              style: note,
            ),
            Text(l10n.trackConvertResamplerQualityDescription, style: note),
          ]),
        ],
        if (_isLosslessTarget && widget.sourceIsLossless)
          field(null, [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    CupertinoIcons.checkmark_seal,
                    size: 13,
                    color: cs.primary,
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    _selectedMaxBitDepth == null &&
                            _selectedMaxSampleRate == null
                        ? l10n.trackConvertLosslessHint
                        : l10n.trackConvertLosslessOutputWithCap(
                            losslessQualityLabel(
                              _quality,
                              originalLabel: labels.original,
                              originalQualityLabel: labels.originalQuality,
                            ),
                          ),
                    style: note,
                  ),
                ),
              ],
            ),
          ]),
        const SizedBox(height: 4),
        field(null, [
          DesktopCheckRow(
            title: l10n.trackConvertKeepOriginal,
            note: l10n.trackConvertKeepOriginalDescription,
            value: _keepOriginal,
            onChanged: (value) => setState(() => _keepOriginal = value),
          ),
        ]),
        const SizedBox(height: 10),
        // A Row so the button keeps its own width at the end.
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            DesktopPushButton(
              label: _confirmLabel(),
              onPressed: _convert,
              accent: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _sheetSurface({required Widget child}) {
    final content = SafeArea(child: child);
    if (!context.isMornye) return content;
    return isDesktopPlatform
        ? MornyeGlassPanel.desktopPanel(child: content)
        : MornyeGlassPanel.overlay(refracts: false, child: content);
  }

  /// Which TPDF Smart dither adds: plain or high-pass.
  Widget _smartDitherType(ColorScheme cs) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final title = l10n.trackConvertDitherSmartType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 2, bottom: 8),
          child: Text(
            title,
            style: textTheme.labelMedium?.copyWith(
              color: cs.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.1,
            ),
          ),
        ),
        SettingsSegmentedChoice<bool>(
          key: const ValueKey('smart-dither-type'),
          selected: _smartDitherHighPass,
          onChanged: (value) => setState(() => _smartDitherHighPass = value),
          semanticLabel: title,
          options: [
            SettingsSegmentOption(
              value: false,
              label: l10n.trackConvertDitherTriangular,
            ),
            SettingsSegmentOption(
              value: true,
              label: l10n.trackConvertDitherTriangularHp,
            ),
          ],
        ),
        Padding(
          padding: EdgeInsets.only(top: context.tokens.gapMd),
          child: Text(
            _smartDitherHighPass
                ? l10n.trackConvertDitherHighPassDescription
                : l10n.trackConvertDitherPlainDescription,
            style: textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  /// How carefully the chosen resampler works: a slider with one stop per
  /// level, moved by dragging or by a tap anywhere on its track.
  Widget _resamplerQuality(ColorScheme cs) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final levels = losslessResamplerQualityOptionsFor(_selectedResampler);
    final quality =
        _selectedResamplerQuality ??
        defaultLosslessResamplerQuality(_selectedResampler);
    final label = l10n.losslessResamplerQualityLabel(quality);
    final note = textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final row = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SliderValueHeader(
          title: l10n.trackConvertResamplerQuality,
          value: label,
        ),
        AppSlider(
          key: const ValueKey('resampler-quality'),
          value: levels.indexOf(quality).toDouble(),
          max: (levels.length - 1).toDouble(),
          divisions: levels.length - 1,
          label: label,
          semanticLabel: l10n.trackConvertResamplerQuality,
          semanticFormatterCallback: (value) =>
              l10n.losslessResamplerQualityLabel(levels[value.round()]),
          onChanged: (value) =>
              setState(() => _selectedResamplerQuality = levels[value.round()]),
        ),
        Text(
          l10n.losslessResamplerQualityDetail(_selectedResampler, quality),
          style: note,
        ),
        SizedBox(height: context.tokens.gapSm),
        Text(l10n.trackConvertResamplerQualityDescription, style: note),
      ],
    );
    return SliderHoldScope(child: row);
  }

  Widget _card(
    ColorScheme cs, {
    required Widget child,
    bool showDivider = true,
  }) {
    if (context.isMornye) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            child,
            if (showDivider) ...[
              const SizedBox(height: 20),
              const Divider(height: 1),
            ],
          ],
        ),
      );
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: settingsGroupColor(context),
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );
  }

  Widget _choiceSection<T>(
    ColorScheme cs,
    String label, {
    required Iterable<T> values,
    required String Function(T value) labelOf,
    required T selected,
    required void Function(T value) onSelect,
    String? description,
    Widget? footer,
  }) {
    // A phone puts the label over the box, as its other sheet groups do.
    final phone = phoneSheetLayout(context);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!phone)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 2, bottom: 12),
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.1,
              ),
            ),
          ),
        // A single choice, so its selection travels between the chips.
        AppChoiceChipGroup(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final value in values)
                _choice(
                  cs,
                  label: labelOf(value),
                  selected: value == selected,
                  onTap: () => setState(() => onSelect(value)),
                ),
            ],
          ),
        ),
        if (description != null)
          Padding(
            padding: EdgeInsets.only(top: context.tokens.gapMd),
            child: Text(
              description,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        if (footer != null)
          Padding(
            padding: EdgeInsets.only(top: context.tokens.gapMd),
            child: footer,
          ),
      ],
    );
    if (!phone) return _card(cs, child: body);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(title: label),
        SettingsGroup(
          connected: true,
          children: [
            // The box spans the sheet whatever the chips' width.
            SizedBox(
              width: double.infinity,
              child: Padding(
                padding: EdgeInsets.all(context.tokens.rowPaddingH),
                child: body,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _choice(
    ColorScheme cs, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    if (context.isMornye) {
      return MornyeFilterChip(
        label: label,
        selected: selected,
        onTap: onTap,
        icon: selected ? CupertinoIcons.checkmark : null,
      );
    }
    return AppChoiceChip(
      singleChoice: true,
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}
