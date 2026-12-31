import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/audio_route_info.dart';
import 'package:mornye/services/link/link_source_names.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/services/usb_output.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/utils/usb_output_status_label.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/audio_analysis_widget.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/hires_check_card.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/playback_source_label.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The way the sound takes to the output, whatever the song itself is.
String audioInfoSignalPathLabel(
  AppLocalizations l10n, {
  required bool cast,
  required bool direct,
  required bool exclusive,
  required String driver,
}) {
  if (cast) return l10n.audioInfoDeviceType('cast');
  if (direct && driver == 'usb_direct') return l10n.audioInfoPathDirect;
  if ((direct && driver == 'aaudio_exclusive') || exclusive) {
    return l10n.audioInfoPathExclusive;
  }
  if (direct && driver == 'android') return l10n.audioInfoPathAndroidUsb;
  return l10n.audioInfoPathSystem;
}

/// Technical details of the playing track, from the file through the
/// processing chain to the output device. [linkSources] names the Mornye
/// Link devices behind network sources (`linkSourceNamesProvider`).
/// [showsSource] adds the playing song's [PlaybackSourceLabel] line under
/// the quality, for a player that leaves it off its face.
Future<void> showAudioInfoSheet(
  BuildContext context, {
  required PlayerMetadataController metadata,
  Map<String, String> linkSources = const {},
  bool showsSource = false,
}) {
  unawaited(metadata.ensureFileMetadata());
  return showAppModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (context) => AppScrollableSheet(
      builder: (context, controller) => ListenableBuilder(
        listenable: metadata,
        builder: (context, child) => showsSource
            ? Consumer(
                builder: (context, ref, _) {
                  // Not while a computer plays in this phone's place.
                  final item = ref.watch(activeRemotePlaybackProvider) == null
                      ? ref.watch(currentMediaItemProvider).value
                      : null;
                  final lines = [
                    ?metadata.qualityLabel,
                    if (item != null)
                      ?PlaybackSourceLabel.describe(context, ref, item),
                  ];
                  return AppBottomSheet(
                    title: context.l10n.audioInfoTitle,
                    subtitle: lines.isEmpty ? null : lines.join('\n'),
                    child: child!,
                  );
                },
              )
            : AppBottomSheet(
                title: context.l10n.audioInfoTitle,
                subtitle: metadata.qualityLabel,
                child: child!,
              ),
        child: _AudioInfoSheet(
          metadata: metadata,
          controller: controller,
          linkSources: linkSources,
        ),
      ),
    ),
  );
}

class _AudioInfoSheet extends StatefulWidget {
  const _AudioInfoSheet({
    required this.metadata,
    required this.controller,
    required this.linkSources,
  });

  final PlayerMetadataController metadata;
  final ScrollController controller;
  final Map<String, String> linkSources;

  @override
  State<_AudioInfoSheet> createState() => _AudioInfoSheetState();
}

class _AudioInfoSheetState extends State<_AudioInfoSheet>
    with WidgetsBindingObserver {
  AudioRouteInfo? _route;
  AudioRouteStream? _stream;
  bool _refreshingRoute = false;
  int? _fileSize;
  String? _loadedPath;
  int _loadGeneration = 0;
  bool _loading = false;
  Timer? _statusTimer;
  (bool?, double?, double?, double?, bool?, bool?, String?)?
  _processingSnapshot;

  /// Shows the copy confirmation on the button, as a page snackbar would be
  /// painted behind this sheet.
  Timer? _copiedTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.metadata.addListener(_load);
    usbAudioStatus.addListener(_usbChanged);
    playbackExclusiveStatus.addListener(_usbChanged);
    _refreshStatus();
    _scheduleStatusRefresh();
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.metadata.removeListener(_load);
    usbAudioStatus.removeListener(_usbChanged);
    playbackExclusiveStatus.removeListener(_usbChanged);
    _statusTimer?.cancel();
    _copiedTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _scheduleStatusRefresh();
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
      unawaited(_load(force: true));
    }
  }

  void _refreshStatus() {
    final handler = musicPlayerRuntime.handler;
    unawaited(handler?.refreshOutputStatus());
    final processing = handler?.processing;
    final snapshot = (
      processing?.direct,
      processing?.normalizationGain,
      processing?.gain,
      processing?.autoMixRate,
      processing?.equalizerActive,
      processing?.normalizationBypassed,
      processing?.castDevice,
    );
    if (snapshot != _processingSnapshot) {
      setState(() => _processingSnapshot = snapshot);
    }
  }

  void _scheduleStatusRefresh() {
    _statusTimer?.cancel();
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _statusTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _refreshStatus();
      unawaited(_refreshRoute());
    });
  }

  Future<void> _refreshRoute() async {
    if (_loading || _refreshingRoute) return;
    _refreshingRoute = true;
    final generation = _loadGeneration;
    try {
      final route = await readAudioRouteInfo();
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _route = route);
    } finally {
      _refreshingRoute = false;
    }
  }

  void _usbChanged() => unawaited(_load(force: true));

  Future<void> _load({bool force = false}) async {
    final path = widget.metadata.filePath;
    if (!force && path == _loadedPath && (_loading || _route != null)) return;
    final generation = ++_loadGeneration;
    // Reading the same song again keeps its rows until the new answer.
    if (path != _loadedPath) {
      _route = null;
      _stream = null;
      _fileSize = null;
    }
    _loadedPath = path;
    _loading = true;
    final results = await Future.wait<Object?>([
      readAudioRouteInfo(path: path),
      _sizeOf(path),
    ]);
    if (!mounted || generation != _loadGeneration) return;
    setState(() {
      _loading = false;
      _route = results[0] as AudioRouteInfo?;
      _stream = _route?.stream;
      _fileSize = results[1] as int?;
    });
  }

  static Future<int?> _sizeOf(String? path) async {
    if (path == null || path.isEmpty) return null;
    try {
      if (path.startsWith('content://')) {
        final size = (await PlatformBridge.safStat(path))['size'];
        return size is num && size > 0 ? size.toInt() : null;
      }
      if (!path.startsWith('/')) return null;
      return await File(path).length();
    } catch (_) {
      return null;
    }
  }

  late Listenable _factsListenable = _buildFactsListenable();

  Listenable _buildFactsListenable() => Listenable.merge([
    widget.metadata,
    usbAudioStatus,
    usbHardwareVolume,
    playbackEqualizer,
    playbackExclusiveStatus,
    playbackExclusiveOutput,
    playbackMixGainChanges,
    playbackSoftwareOutputGain,
    playbackOutputDeviceName,
  ]);

  @override
  void didUpdateWidget(covariant _AudioInfoSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.metadata, widget.metadata)) {
      oldWidget.metadata.removeListener(_load);
      widget.metadata.addListener(_load);
      _factsListenable = _buildFactsListenable();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _factsListenable,
    builder: (context, _) {
      final facts = _AudioFacts(
        l10n: context.l10n,
        metadata: widget.metadata.metadata ?? const {},
        loading: widget.metadata.loading,
        path: widget.metadata.filePath,
        fileSize: _fileSize,
        route: _route,
        stream: _stream,
        usb: usbAudioStatus.value,
        usbVolume: usbHardwareVolume.value,
        equalizer: playbackEqualizer.value,
        processing: musicPlayerRuntime.handler?.processing,
        settings: musicPlayerRuntime.settings,
        exclusiveStatus: playbackExclusiveStatus.value,
        // The deck applies the Windows volume itself in exclusive mode.
        softwareVolume:
            playbackMixGain * (playbackSoftwareOutputGain.value ?? 1),
        linkDevice: linkSourceName(
          widget.linkSources,
          widget.metadata.filePath,
        ),
      );
      final sections = facts.sections();
      final path = widget.metadata.filePath;
      final analyzable =
          path != null &&
          path.isNotEmpty &&
          !const {'http', 'https'}.contains(Uri.tryParse(path)?.scheme);
      final format = widget.metadata.metadata?['format']?.toString();
      final copyLabel = _copiedTimer == null
          ? context.l10n.audioInfoCopy
          : context.l10n.audioInfoCopied;
      return SingleChildScrollView(
        controller: widget.controller,
        padding: EdgeInsets.only(
          bottom: _desktop(context) ? 0 : context.tokens.gapLg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final section in sections) ...[
              _SectionHeader(title: section.title),
              _FactGroup(
                children: [
                  for (final (index, fact) in section.facts.indexed)
                    _FactRow(
                      fact: fact,
                      last: index == section.facts.length - 1,
                    ),
                ],
              ),
            ],
            if (analyzable) ...[
              _SectionHeader(title: context.l10n.audioInfoAnalysis),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: _groupInset(context)),
                child: Column(
                  children: [
                    AudioAnalysisCard(filePath: path, codecHint: format),
                    if (HiResCheckCard.isCandidate(path, format)) ...[
                      SizedBox(height: context.tokens.gapLg),
                      HiResCheckCard(filePath: path, formatHint: format),
                    ],
                  ],
                ),
              ),
            ],
            if (_desktop(context))
              Padding(
                padding: EdgeInsets.symmetric(horizontal: _groupInset(context)),
                child: DesktopSheetButtons(
                  children: [
                    DesktopPushButton(
                      key: const ValueKey('audio-info-copy'),
                      label: copyLabel,
                      onPressed: () => _copy(context, sections),
                    ),
                  ],
                ),
              )
            else ...[
              SizedBox(height: context.tokens.gapLg),
              if (context.isMornye)
                _FactGroup(
                  children: [
                    CupertinoButton(
                      minimumSize: Size.square(context.tokens.minTouchTarget),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      onPressed: () => _copy(context, sections),
                      child: Text(
                        copyLabel,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                )
              else
                Center(
                  child: ExpressiveButton(
                    tonal: true,
                    // The check pops in as the copy lands.
                    icon: GlyphSwap(
                      value: _copiedTimer == null,
                      child: AppIcon(
                        _copiedTimer == null ? Icons.copy_rounded : Icons.check,
                      ),
                    ),
                    onPressed: () => _copy(context, sections),
                    child: Text(copyLabel),
                  ),
                ),
            ],
          ],
        ),
      );
    },
  );

  Future<void> _copy(BuildContext context, List<_Section> sections) async {
    final report = StringBuffer(widget.metadata.qualityLabel ?? '');
    for (final section in sections) {
      report
        ..writeln()
        ..writeln()
        ..writeln(section.title);
      for (final fact in section.facts) {
        report.writeln('${fact.label}: ${fact.value}');
        if (fact.detail case final detail?) report.writeln(detail);
      }
    }
    await Clipboard.setData(ClipboardData(text: report.toString().trim()));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() {
      _copiedTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _copiedTimer = null);
      });
    });
  }
}

/// How far a group stands from the sheet's sides. A Mornye group shares its
/// edge with the sheet's title; Material groups keep the settings inset.
double _groupInset(BuildContext context) =>
    context.isMornye ? context.tokens.gapXl : context.tokens.gapLg;

/// Mornye on a computer lists the facts as a small info panel: bold 13 pt
/// headings, 13 pt rows with gray values and hairlines, no filled groups.
bool _desktop(BuildContext context) => context.isMornye && isDesktopPlatform;

/// A section's header, on the row text of the group under it.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    if (_desktop(context)) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: _groupInset(context)),
        child: DesktopSheetHeading(title),
      );
    }
    // On the row text: the group's inset plus its rows' 16.
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _groupInset(context) + context.tokens.gapLg,
      ),
      child: SettingsSectionHeader(title: title, horizontalInset: false),
    );
  }
}

/// Mornye sheets are glass, so a settings cell color would vanish into them;
/// rows use the translucent control fill, like the track details page.
class _FactGroup extends StatelessWidget {
  const _FactGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!context.isMornye) {
      return SettingsGroup(connected: true, children: children);
    }
    if (_desktop(context)) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: _groupInset(context)),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _groupInset(context),
        vertical: 4,
      ),
      child: Material(
        color: MornyeTheme.controlFill(context),
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({required this.fact, required this.last});

  final _Fact fact;
  final bool last;

  static final _digits = RegExp(r'\d+');

  /// [value] with only its digits at one width. On the whole value some
  /// fonts widen the hyphen too, which pulls "Hi-Res" and "16-bit" apart.
  static TextSpan _withTabularDigits(String value) {
    final spans = <TextSpan>[];
    var end = 0;
    for (final match in _digits.allMatches(value)) {
      if (match.start > end) {
        spans.add(TextSpan(text: value.substring(end, match.start)));
      }
      spans.add(
        TextSpan(
          text: match[0],
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      );
      end = match.end;
    }
    if (end < value.length) spans.add(TextSpan(text: value.substring(end)));
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (_desktop(context)) return _buildDesktop(colors);
    final tokens = context.tokens;
    final mornye = context.isMornye;
    // Mornye rows line up with the section header, as in iOS inset lists.
    final inset = mornye ? 16.0 : tokens.rowPaddingH;
    final valueStyle =
        (mornye ? theme.textTheme.bodyLarge : theme.textTheme.bodyMedium)
            ?.copyWith(
              color: fact.emphasis ? colors.primary : colors.onSurfaceVariant,
              fontWeight: fact.emphasis ? FontWeight.w600 : null,
            );
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: inset,
                vertical: tokens.rowPaddingVCompact,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    // The value keeps its natural width up to just over half the
                    // row, so short values never squeeze long labels onto two lines.
                    builder: (context, constraints) => Row(
                      children: [
                        Expanded(
                          child: Text(
                            fact.label,
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                        SizedBox(width: tokens.gapMd),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.55,
                          ),
                          child: Text.rich(
                            _withTabularDigits(fact.value),
                            textAlign: TextAlign.end,
                            style: valueStyle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (fact.detail case final detail?) ...[
                    SizedBox(height: tokens.gapSm),
                    Text(detail, style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
            ),
          ),
          if (!last && !settingsRowsConnected(context))
            Divider(
              height: 1,
              indent: inset,
              endIndent: mornye ? 0 : inset,
              color: mornye
                  ? MornyeTheme.metadataDividerColor(context)
                  : colors.outlineVariant.withValues(alpha: 0.3),
            ),
        ],
      ),
    );
  }
}

extension on _FactRow {
  /// A 13 pt label with its value in gray at the end, an 11 pt detail
  /// under them and a hairline below unless [last].
  Widget _buildDesktop(ColorScheme colors) {
    final detail = fact.detail;
    return MergeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 28),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) => Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            fact.label,
                            style: TextStyle(
                              fontSize: 13,
                              height: 16 / 13,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.55,
                          ),
                          child: Text.rich(
                            _FactRow._withTabularDigits(fact.value),
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 13,
                              height: 16 / 13,
                              color: fact.emphasis
                                  ? colors.primary
                                  : colors.onSurfaceVariant,
                              fontWeight: fact.emphasis
                                  ? FontWeight.w600
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (detail != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: TextStyle(
                        fontSize: 11,
                        height: 14 / 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!last) const DesktopHairline(),
        ],
      ),
    );
  }
}

class _Section {
  const _Section(this.title, this.facts);

  final String title;
  final List<_Fact> facts;
}

class _Fact {
  const _Fact(this.label, this.value, {this.emphasis = false, this.detail});

  final String label;
  final String value;
  final bool emphasis;
  final String? detail;
}

const _losslessFormats = {'flac', 'alac', 'wav', 'aiff', 'ape', 'wv', 'pcm'};

/// Derives the displayed facts; kept separate from widgets so the copied
/// report matches the sheet exactly.
class _AudioFacts {
  _AudioFacts({
    required this.l10n,
    required this.metadata,
    required this.loading,
    required this.path,
    required this.fileSize,
    required this.route,
    required this.stream,
    required this.usb,
    required this.usbVolume,
    required this.equalizer,
    required this.processing,
    required this.settings,
    required this.exclusiveStatus,
    required this.softwareVolume,
    this.linkDevice,
  });

  final AppLocalizations l10n;
  final Map<String, dynamic> metadata;
  final bool loading;
  final String? path;
  final int? fileSize;
  final AudioRouteInfo? route;
  final AudioRouteStream? stream;
  final UsbAudioStatus usb;
  final UsbVolumeState? usbVolume;
  UsbVolumeState? get _softwareControl =>
      direct && usb.driver == 'usb_direct' && usbVolume?.software == true
      ? usbVolume
      : null;
  final EqualizerSettings equalizer;
  final PlaybackProcessing? processing;
  final AppSettings settings;
  final ExclusiveOutputStatus exclusiveStatus;
  final double softwareVolume;

  /// The paired computer or phone the network song plays from.
  final String? linkDevice;

  late final String format = (metadata['format'] ?? '').toString().trim();
  late final String codec = (metadata['audio_codec'] ?? '').toString().trim();
  late final int? sampleRate =
      readPositiveInt(metadata['sample_rate']) ?? stream?.sampleRate;
  late final int? bitDepth =
      readPositiveInt(metadata['bit_depth']) ?? stream?.pcmBits;
  late final int? channels =
      stream?.channels ?? readPositiveInt(metadata['channels']);
  late final int? bitrateKbps =
      readPositiveInt(metadata['bitrate']) ??
      ((stream?.bitrate ?? 0) > 0 ? stream!.bitrate! ~/ 1000 : null);
  late final int? durationSeconds = readPositiveInt(metadata['duration']);
  late final bool lossless =
      _losslessFormats.contains(format.toLowerCase()) ||
      _losslessFormats.contains(codec.toLowerCase());
  late final bool direct =
      (processing?.direct ?? false) && usb.reason == 'active';

  /// An AAudio stream that still goes through Android's mixer.
  late final bool sharedStream = direct && usb.driver == 'aaudio_shared';
  late final bool exclusive = exclusiveStatus == ExclusiveOutputStatus.active;

  List<_Section> sections() => [
    _Section(l10n.audioInfoSource, _source()),
    if (_signal().isNotEmpty) _Section(l10n.audioInfoSignal, _signal()),
    _Section(l10n.audioInfoLoudness, _loudness()),
    _Section(l10n.audioInfoProcessing, _processing()),
    if (_output().isNotEmpty) _Section(l10n.audioInfoOutput, _output()),
  ];

  List<_Fact> _source() {
    final hiRes =
        lossless && ((bitDepth ?? 0) > 16 || (sampleRate ?? 0) > 48000);
    return [
      _Fact(
        l10n.audioInfoQuality,
        hiRes
            ? l10n.audioInfoHiResLossless
            : lossless
            ? l10n.audioInfoLossless
            : l10n.audioInfoLossy,
        emphasis: true,
      ),
      if (format.isNotEmpty) _Fact(l10n.audioInfoFormat, format.toUpperCase()),
      if (codec.isNotEmpty || stream?.mime != null)
        _Fact(
          l10n.audioInfoCodec,
          [
            if (codec.isNotEmpty) codec.toUpperCase(),
            ?stream?.mime,
          ].join(' · '),
        ),
      if (sampleRate != null)
        _Fact(l10n.audioInfoSampleRate, _khz(sampleRate!)),
      if (bitDepth != null) _Fact(l10n.audioInfoBitDepth, '$bitDepth-bit'),
      if (channels != null)
        _Fact(l10n.audioInfoChannels, l10n.audioInfoChannelCount(channels!)),
      if (bitrateKbps != null)
        _Fact(l10n.audioInfoBitrate, '${_thousands(bitrateKbps!)} kbps'),
      if (durationSeconds != null)
        _Fact(l10n.audioInfoDuration, formatClock(durationSeconds!)),
      if (fileSize != null)
        _Fact(l10n.audioInfoFileSize, formatBytes(fileSize!)),
      if (_pcmKbps case final pcm? when bitrateKbps != null)
        _Fact(
          l10n.audioInfoCompression,
          l10n.audioInfoCompressionValue(
            (bitrateKbps! / pcm * 100).toStringAsFixed(lossless ? 0 : 1),
          ),
        ),
      if (_location case final location?)
        _Fact(l10n.audioInfoLocation, location),
    ];
  }

  double? get _pcmKbps {
    final rate = sampleRate, bits = lossless ? bitDepth : 16, ch = channels;
    if (rate == null || bits == null || ch == null) return null;
    return rate * bits * ch / 1000;
  }

  String? get _location {
    final path = this.path;
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('network://')) {
      final device = linkDevice;
      return device == null
          ? l10n.audioInfoLocationNetwork
          : l10n.audioInfoLocationLink(device);
    }
    if (path.startsWith('content://')) return l10n.audioInfoLocationShared;
    if (path.startsWith('/')) return l10n.audioInfoLocationLocal;
    return null;
  }

  List<_Fact> _signal() => [
    if (_pcmKbps case final pcm? when lossless)
      _Fact(l10n.audioInfoPcmRate, '${_thousands(pcm.round())} kbps'),
    if (sampleRate != null)
      _Fact(
        l10n.audioInfoFrequencyRange,
        l10n.audioInfoFrequencyRangeValue(_khz(sampleRate! ~/ 2)),
      ),
    if (bitDepth case final bits? when lossless)
      _Fact(l10n.audioInfoDynamicRange, '${(6.02 * bits).round()} dB'),
  ];

  List<_Fact> _loudness() {
    final tags = [
      (l10n.audioInfoTrackGain, metadata['replaygain_track_gain'], false),
      (l10n.audioInfoTrackPeak, metadata['replaygain_track_peak'], true),
      (l10n.audioInfoAlbumGain, metadata['replaygain_album_gain'], false),
      (l10n.audioInfoAlbumPeak, metadata['replaygain_album_peak'], true),
    ];
    final facts = [
      for (final (label, raw, peak) in tags)
        if (_number(raw) case final value?)
          _Fact(label, peak ? _peak(value) : _db(value)),
    ];
    final gain = processing?.normalizationGain ?? 1;
    final String normalization;
    if (!settings.playbackNormalization) {
      normalization = l10n.audioInfoOff;
    } else if (direct ||
        songsLeaveUnchanged(settings, usbOutput.value) ||
        processing?.normalizationBypassed == true) {
      normalization = l10n.audioInfoBypassed;
    } else if (gain > 0 && gain != 1) {
      normalization = l10n.audioInfoApplied(
        _db(20 * math.log(gain) / math.ln10),
      );
    } else {
      normalization = processing == null
          ? l10n.audioInfoUnavailable
          : l10n.audioInfoUnityGain;
    }
    return [
      if (facts.isEmpty)
        _Fact(
          l10n.audioInfoTrackGain,
          loading ? l10n.linkFileReading : l10n.audioInfoNoGainTags,
        ),
      ...facts,
      _Fact(l10n.libraryPlaybackNormalization, normalization),
      if (processing?.gain case final gain?
          when gain > 0 && (gain - 1).abs() > 0.000001)
        _Fact(
          l10n.playbackGainTitle,
          l10n.audioInfoApplied(_db(20 * math.log(gain) / math.ln10)),
        ),
    ];
  }

  List<_Fact> _processing() {
    final cast = processing?.castDevice != null;
    final signalPath = audioInfoSignalPathLabel(
      l10n,
      cast: cast,
      direct: direct,
      exclusive: exclusive,
      driver: usb.driver,
    );
    final eq = !equalizer.enabled
        ? l10n.audioInfoOff
        : direct || cast
        ? l10n.audioInfoBypassed
        : processing?.equalizerActive != true
        ? l10n.audioInfoUnavailable
        : [
            l10n.audioInfoOn,
            equalizer.parametric
                ? l10n.equalizerFilterCount(equalizer.filters.length)
                : l10n.audioInfoBands(equalizer.gains.length),
            if (equalizer.inputGain != 0)
              '${l10n.equalizerPreamp} ${_db(equalizer.inputGain)}',
            if (equalizer.compressor) l10n.equalizerCompressor,
          ].join(' · ');
    final rate = processing?.autoMixRate ?? 1;
    final decoder = stream?.decoder;
    return [
      _Fact(l10n.audioInfoPlayer, l10n.audioInfoPlayerValue),
      _Fact(l10n.audioInfoSignalPath, signalPath),
      if (!cast && (settings.usbBitPerfect || direct))
        _Fact(l10n.usbBitPerfect, usbOutputStatusLabel(l10n, usb)),
      if (!cast && !direct && decoder != null)
        _Fact(
          l10n.audioInfoDecoder,
          [
            decoder,
            if (stream?.hardwareDecoder case final hardware?)
              hardware ? l10n.audioInfoHardware : l10n.audioInfoSoftware,
          ].join(' · '),
        ),
      _Fact(l10n.equalizerTitle, eq),
      _Fact(
        'AutoMix',
        !cast &&
                settings.autoMix &&
                !songsLeaveUnchanged(settings, usbOutput.value) &&
                !playbackExclusiveOutput.value
            ? l10n.audioInfoOn
            : l10n.audioInfoOff,
      ),
      if ((rate - 1).abs() > 0.001)
        _Fact(l10n.audioInfoTempo, '${rate.toStringAsFixed(3)}×'),
      if (!cast && _resampling != null)
        _Fact(l10n.audioInfoResampling, _resampling!),
      _Fact(
        l10n.audioInfoBitPerfect,
        cast
            ? l10n.audioInfoBitPerfectUnverified
            : switch (_bitPerfect) {
                AudioBitPerfectStatus.verified =>
                  l10n.audioInfoBitPerfectActive,
                // iOS offers apps no direct or exclusive output, so no setting
                // changes this there.
                AudioBitPerfectStatus.systemMixed =>
                  route?.platform == 'ios'
                      ? l10n.audioInfoBitPerfectNoIos
                      : l10n.audioInfoBitPerfectNo,
                AudioBitPerfectStatus.processed =>
                  l10n.audioInfoBitPerfectProcessed,
                AudioBitPerfectStatus.unverified =>
                  l10n.audioInfoBitPerfectUnverified,
                AudioBitPerfectStatus.lossySource =>
                  l10n.audioInfoBitPerfectLossy,
                AudioBitPerfectStatus.resampled =>
                  l10n.audioInfoBitPerfectResampled,
              },
        emphasis: _bitPerfect == AudioBitPerfectStatus.verified,
      ),
    ];
  }

  // EQ settings alone do not confirm which filters the engine applied.
  AudioBitPerfectStatus get _bitPerfect => audioBitPerfectStatus(
    directActive: direct && !sharedStream,
    exclusiveActive: exclusive,
    normalizationGain:
        (processing?.normalizationGain ?? 1) * (processing?.gain ?? 1),
    tempo: processing?.autoMixRate ?? 1,
    softwareVolume: softwareVolume,
    usbSoftwareDb: _softwareControl?.currentDb ?? 0,
    lossySource: usb.lossy,
    resampled: usb.outputSampleRate != null,
  );

  bool get _bluetoothFormatUnreported =>
      !direct && route?.bluetoothFormatUnreported == true;

  bool get _androidOutputUnreported =>
      (!direct || sharedStream) && route?.platform == 'android';

  int? get _outputRate {
    if (direct && !sharedStream) return usb.outputSampleRate ?? usb.sampleRate;
    // Shared mixer properties cannot describe an exclusive engine's output.
    if (exclusive || _androidOutputUnreported) return null;
    return route?.device?.mixerSampleRate ?? route?.mixerSampleRate;
  }

  String? get _resampling {
    if (_androidOutputUnreported) return l10n.audioInfoAndroidNotReported;
    final source = sampleRate, output = _outputRate;
    if (source == null || output == null) return null;
    if (_bitPerfect == AudioBitPerfectStatus.verified || source == output) {
      return l10n.audioInfoResamplingNone;
    }
    return '${_khz(source)} → ${_khz(output)}';
  }

  List<_Fact> _output() {
    if (processing?.castDevice case final name?) {
      return [
        _Fact(
          l10n.audioInfoDevice,
          name.isEmpty ? l10n.audioInfoDeviceType('cast') : name,
        ),
      ];
    }
    final route = this.route;
    final device = route?.device;
    final bufferMs = route?.bufferMs;
    final volume = route?.volume;
    return [
      if (direct && usb.device?.isNotEmpty == true)
        _Fact(l10n.audioInfoDevice, usb.device!)
      else if (device != null)
        _Fact(
          l10n.audioInfoDevice,
          [
            if (device.type != 'other' || device.name.isEmpty)
              l10n.audioInfoDeviceType(device.type),
            if (device.name.isNotEmpty) device.name,
          ].join(' · '),
        )
      else
        _Fact(
          l10n.audioInfoDevice,
          playbackOutputDeviceName.value.isNotEmpty
              ? playbackOutputDeviceName.value
              : exclusive && playbackExclusiveDevice.value.isNotEmpty
              ? playbackExclusiveDevice.value
              : l10n.audioInfoUnavailable,
        ),
      if (_outputRate case final rate?)
        _Fact(l10n.audioInfoOutputRate, _khz(rate)),
      if (_bluetoothFormatUnreported) ...[
        _Fact(
          l10n.audioInfoBluetoothFormat,
          l10n.audioInfoBluetoothUnavailable,
          detail: l10n.audioInfoBluetoothUnavailableHint,
        ),
      ],
      if (_androidOutputUnreported) ...[
        if (!_bluetoothFormatUnreported)
          _Fact(l10n.audioInfoOutputRate, l10n.audioInfoAndroidNotReported),
        if (route?.mixerSampleRate case final rate?)
          _Fact(l10n.audioInfoSystemDefaultRate, _khz(rate)),
      ],
      if (direct && usb.bitDepth != null)
        _Fact(
          l10n.audioInfoOutputFormat,
          [
            '${usb.bitDepth}-bit',
            if (usb.transport != 'pcm') usb.transport.toUpperCase(),
          ].join(' · '),
        )
      else if (device?.mixerBitDepth case final bits?
          when !exclusive && !_androidOutputUnreported)
        _Fact(l10n.audioInfoOutputFormat, '$bits-bit'),
      if (device != null && route?.platform == 'android')
        _Fact(
          _bluetoothFormatUnreported
              ? l10n.audioInfoAndroidPcmRates
              : l10n.audioInfoDeviceRates,
          device.sampleRates.isEmpty
              ? l10n.audioInfoAnyRate
              : device.sampleRates.map(_khz).join(', '),
        ),
      if (device != null && (device.bitDepths.isNotEmpty || device.floatOutput))
        _Fact(
          _bluetoothFormatUnreported
              ? l10n.audioInfoAndroidPcmFormats
              : l10n.audioInfoDeviceFormats,
          [
            for (final bits in device.bitDepths)
              if (bits != 32 || !device.floatOutput) '$bits-bit',
            if (device.floatOutput) '32-bit float',
          ].join(', '),
        ),
      if (route?.outputChannels case final count?)
        _Fact(l10n.audioInfoChannels, l10n.audioInfoChannelCount(count)),
      if (bufferMs != null)
        _Fact(
          _bluetoothFormatUnreported
              ? l10n.audioInfoSystemDefaultBuffer
              : l10n.audioInfoBuffer,
          [
            '${bufferMs.toStringAsFixed(1)} ms',
            if (route?.framesPerBuffer case final frames?) '$frames frames',
          ].join(' · '),
        ),
      if (route?.outputLatencyMs case final latency?)
        _Fact(l10n.audioInfoLatency, '${latency.toStringAsFixed(1)} ms'),
      if (route?.lowLatency case final supported?)
        _Fact(l10n.audioInfoLowLatency, _supported(supported)),
      if (route?.proAudio case final supported?)
        _Fact(l10n.audioInfoProAudio, _supported(supported)),
      if (route?.spatialAvailable != null || route?.spatialEnabled != null)
        _Fact(
          l10n.audioInfoSpatial,
          route?.spatialAvailable == false
              ? l10n.audioInfoUnavailable
              : route?.spatialEnabled == true
              ? l10n.audioInfoOn
              : l10n.audioInfoOff,
        ),
      if (route?.headTracking == true)
        _Fact(l10n.audioInfoHeadTracking, l10n.audioInfoSupported),
      if (_softwareControl case final level?)
        _Fact(l10n.usbSoftwareVolume, level.dbLabel(level.currentDb))
      else if (route?.fixedVolume == true || direct)
        _Fact(l10n.nowPlayingVolume, l10n.audioInfoFixedVolume)
      else if (volume != null)
        _Fact(
          l10n.nowPlayingVolume,
          route?.maxVolume != null
              ? '${volume.round()} / ${route!.maxVolume}'
              : '${(volume * 100).round()}%',
        ),
    ];
  }

  String _supported(bool value) =>
      value ? l10n.audioInfoSupported : l10n.audioInfoNotSupported;
}

String _khz(int hz) {
  final khz = hz / 1000;
  final text = khz == khz.roundToDouble()
      ? khz.toStringAsFixed(0)
      : khz.toStringAsFixed(khz * 10 == (khz * 10).roundToDouble() ? 1 : 2);
  return '$text kHz';
}

String _thousands(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// Signed decibels with a true minus sign.
String _db(double value) {
  final text = value.abs().toStringAsFixed(2);
  if (value.abs() < 0.005) return '0.00 dB';
  return '${value < 0 ? '−' : '+'}$text dB';
}

/// A linear sample peak with its level in dBFS.
String _peak(double value) {
  if (value <= 0) return value.toStringAsFixed(6);
  final dbfs = 20 * math.log(value) / math.ln10;
  return '${value.toStringAsFixed(6)} · ${_db(dbfs).replaceFirst(' dB', ' dBFS')}';
}

final _numberPattern = RegExp(r'[-+]?\d+(?:\.\d+)?');

/// Reads tag values such as "-6.52 dB" or "0.988831".
double? _number(Object? raw) {
  if (raw is num) return raw.toDouble();
  final match = _numberPattern.firstMatch(raw?.toString() ?? '');
  return match == null ? null : double.tryParse(match[0]!);
}
