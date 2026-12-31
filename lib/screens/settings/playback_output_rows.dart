part of 'playback_settings_page.dart';

/// Material's output part: one choice of what songs play through, the values
/// that can be set by hand for it, and what the device in use can do.
extension _OutputPart on _PlaybackSettingsPageState {
  OutputTuning get _tuning => settings.outputTuning;

  List<Widget> _outputSlivers() => [
    if (androidAudio)
      ..._androidOutputSlivers()
    else if (isDesktopPlatform)
      ..._computerOutputSlivers()
    else
      ..._otherOutputSlivers(),
  ];

  List<Widget> _androidOutputSlivers() {
    final l10n = context.l10n;
    final dac = ref.watch(usbOutputProvider);
    final output = PlaybackOutput.onAndroid(settings);
    final passes = dac?.androidPassesSongs ?? true;
    Widget choice(
      PlaybackOutput way,
      IconData icon,
      String title,
      String subtitle, {
      bool enabled = true,
    }) => _OutputChoice(
      icon: icon,
      title: title,
      subtitle: subtitle,
      selected: output == way,
      enabled: enabled || output == way,
      status: output == way
          ? _outputStatus(way, dac)
          // The way that fits a DAC nobody listens through yet.
          : output == PlaybackOutput.automatic &&
                dac != null &&
                dac.connected &&
                way ==
                    (passes ? PlaybackOutput.usbDac : PlaybackOutput.usbDirect)
          ? l10n.outputConnected(dac.name ?? l10n.outputUsbDac)
          : null,
      onTap: () => _chooseOutput(way),
    );
    return [
      ...settingsSectionSlivers(
        title: l10n.outputPlayThrough,
        connected: true,
        children: [
          choice(
            PlaybackOutput.automatic,
            Icons.volume_up_outlined,
            l10n.outputAutomatic,
            l10n.outputAutomaticHint,
          ),
          choice(
            PlaybackOutput.usbDac,
            Icons.usb,
            l10n.outputUsbDac,
            passes ? l10n.outputUsbDacHint : l10n.outputUsbDacNeedsAndroid,
            enabled: passes,
          ),
          choice(
            PlaybackOutput.usbDirect,
            Icons.cable,
            l10n.outputUsbDirect,
            l10n.outputUsbDirectHint,
          ),
          choice(
            PlaybackOutput.hiResPlayer,
            Icons.headphones_outlined,
            l10n.outputHiResPlayer,
            l10n.outputHiResPlayerHint,
          ),
        ],
      ),
      _outputNote(
        output != PlaybackOutput.automatic,
        '${l10n.outputRests}\n${l10n.outputNextSong}',
      ),
      _manualGroup(
        visible: output == PlaybackOutput.usbDac,
        title: dac?.name ?? l10n.outputUsbDac,
        children: [_bitDepthRow(), _usbBufferRow()],
      ),
      _manualGroup(
        visible: output == PlaybackOutput.usbDirect,
        title: dac?.directName ?? dac?.name ?? l10n.outputUsbDac,
        children: [
          const _UsbSoftwareVolumeRow(),
          _usbVolumeRow(material: true),
          _maxRateRow(),
          _bitDepthRow(),
          _usbDsdRow(),
          _filterRow(),
          _usbDitherRow(),
          _usbQueueRow(),
          _usbTransferRow(),
          _usbFixedVolumeRow(),
        ],
      ),
      _manualGroup(
        visible: output == PlaybackOutput.hiResPlayer,
        title: 'AAudio',
        children: [
          _sharingRow(),
          // Android gives an exclusive stream in one mode only.
          if (_tuning.aaudioSharing == AAudioSharing.shared) _performanceRow(),
          _aaudioFormatRow(),
          _burstsRow(),
        ],
      ),
      ...settingsSectionSlivers(
        title: l10n.outputHeadphones,
        connected: true,
        children: [
          const _SpatialAudioItem(platform: SpatialAudioPlatform.android),
          // What follows is the new engine's: the old one takes no values.
          _newEngineRow(),
          SettingsReveal(
            visible: settings.media3Engine,
            child: _trackFormatRow(),
          ),
          SettingsReveal(
            visible: settings.media3Engine,
            child: _trackBufferRow(),
          ),
          _skipSilenceRow(),
        ],
      ),
      ..._manualEndSlivers(),
    ];
  }

  List<Widget> _computerOutputSlivers() {
    final l10n = context.l10n;
    final exclusive =
        PlaybackOutput.onComputer(settings) == PlaybackOutput.exclusive;
    final driver = switch (defaultTargetPlatform) {
      TargetPlatform.windows => 'WASAPI',
      TargetPlatform.linux => 'ALSA',
      _ => 'Core Audio',
    };
    void choose(bool exclusive) =>
        ref.read(settingsProvider.notifier).setExclusiveOutput(exclusive);
    return [
      ...settingsSectionSlivers(
        title: l10n.outputPlayThrough,
        connected: true,
        children: [
          _OutputChoice(
            icon: Icons.volume_up_outlined,
            title: l10n.outputAutomatic,
            subtitle: l10n.outputAutomaticComputerHint,
            selected: !exclusive,
            onTap: () => choose(false),
          ),
          _OutputChoice(
            icon: Icons.lock_outline,
            title: l10n.outputExclusive,
            subtitle: l10n.outputExclusiveHint(driver),
            selected: exclusive,
            status: exclusive
                ? switch (ref.watch(exclusiveOutputStatusProvider)) {
                    ExclusiveOutputStatus.pending =>
                      l10n.exclusiveOutputPending,
                    ExclusiveOutputStatus.active => l10n.exclusiveOutputActive,
                    ExclusiveOutputStatus.unavailable => exclusiveOutputLabels(
                      l10n,
                    ).unavailable,
                  }
                : null,
            onTap: () => choose(true),
          ),
        ],
      ),
      _outputNote(exclusive, l10n.outputExclusiveRests),
      _manualGroup(
        visible: exclusive,
        title: driver,
        children: [
          if (linuxDevice)
            _AlsaDeviceItem(device: settings.exclusiveOutputDevice),
          _computerRateRow(),
          // A song at its own rate passes no filter.
          if (_tuning.computerRate > 0) _filterLengthRow(),
          _computerFormatRow(),
          _computerBufferRow(),
          if (defaultTargetPlatform != TargetPlatform.macOS)
            _deviceBufferRow(driver),
        ],
      ),
      if (defaultTargetPlatform == TargetPlatform.windows)
        ...settingsSectionSlivers(
          title: 'Dolby Atmos',
          connected: true,
          children: [
            const WindowsDolbySettingItem(),
            if (settings.windowsDolbyEngine &&
                _PlaybackSettingsPageState._dolbyLoudnessSupported)
              _dolbyLoudnessChoice(),
          ],
        ),
      if (macSpatialAudio)
        ...settingsSectionSlivers(
          title: l10n.outputHeadphones,
          connected: true,
          children: const [
            _SpatialAudioItem(
              platform: SpatialAudioPlatform.macos,
              showDivider: false,
            ),
          ],
        ),
      ..._manualEndSlivers(),
    ];
  }

  Widget _manualGroup({
    required bool visible,
    required String title,
    required List<Widget> children,
  }) => SliverToBoxAdapter(
    child: SettingsRevealSlot.section(
      visible: visible,
      title: title,
      connected: true,
      children: children,
    ),
  );

  /// The way back to the app's own values, then what the device can do.
  List<Widget> _manualEndSlivers() {
    final l10n = context.l10n;
    return [
      SliverToBoxAdapter(
        child: SettingsRevealSlot(
          child: _tuning == const OutputTuning()
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: SettingsGroup(
                    children: [
                      SettingsItem(
                        icon: Icons.restart_alt,
                        title: l10n.outputReset,
                        subtitle: l10n.outputResetHint,
                        trailing: const SizedBox.shrink(),
                        onTap: () => _tune(const OutputTuning()),
                      ),
                    ],
                  ),
                ),
        ),
      ),
      const SliverToBoxAdapter(child: _OutputDeviceFacts()),
    ];
  }

  /// What the output passes by, under the choice it belongs to.
  Widget _outputNote(bool visible, String message) => SliverToBoxAdapter(
    child: SettingsRevealSlot(
      child: visible
          ? Builder(
              // A search shows rows, not what belongs to the page.
              builder: (context) =>
                  SettingsPartScope.maybeOf(context)?.only == null
                  ? SettingsInfoCard(icon: Icons.info_outline, message: message)
                  : const SizedBox.shrink(),
            )
          : null,
    ),
  );

  /// What the chosen [way] does now.
  String? _outputStatus(PlaybackOutput way, UsbOutput? dac) {
    final l10n = context.l10n;
    if (way == PlaybackOutput.automatic) return null;
    if (way.isUsb && dac?.connected == false) return l10n.usbBitPerfectNoDevice;
    final status = ref.watch(usbStatusProvider);
    return switch (status.reason) {
      'idle' || 'no_usb' when way.isUsb => l10n.usbBitPerfectPending,
      // These speak of a USB output, which the hi-res player is not.
      'idle' ||
      'no_usb' ||
      'ready' ||
      'preparing' ||
      'route_changed' when !way.isUsb => l10n.exclusiveOutputPending,
      _ => usbOutputStatusLabel(l10n, status),
    };
  }

  /// The first step to a DAC asks for its volume; between the two ways to
  /// one it has been asked.
  Future<void> _chooseOutput(PlaybackOutput way) async {
    final before = PlaybackOutput.onAndroid(settings);
    if (way == before) return;
    if (way.isUsb &&
        !before.isUsb &&
        !await showOutputVolumeQuestion(context)) {
      return;
    }
    if (mounted) ref.read(settingsProvider.notifier).setPlaybackOutput(way);
  }

  /// A row for one value: what it is now, and what it does.
  Widget _valueRow<T>({
    required IconData icon,
    required String title,
    required String hint,
    required T value,
    required Map<T, String> labels,
    Map<T, String> hints = const {},
    required ValueChanged<T> onChanged,
  }) => SettingsItem(
    icon: icon,
    title: title,
    subtitle: hint,
    footer: _NowLine(labels[value] ?? '$value'),
    onTap: () => showAppChoiceSheet<T>(
      context: context,
      title: title,
      // Never the same line above the choices and under one of them.
      subtitle: hints.containsValue(hint) ? null : hint,
      selected: value,
      choices: [
        for (final MapEntry(key: choice, value: label) in labels.entries)
          AppChoice(choice, null, label, subtitle: hints[choice]),
      ],
      onSelected: onChanged,
    ),
  );

  /// "Automatic", with what that is where it is known.
  String _auto([String? own]) =>
      [context.l10n.outputAutomatic, ?own].join(' · ');

  Map<int, String> _milliseconds(List<int> choices, [int? own]) => {
    for (final ms in choices)
      ms: ms == 0 ? _auto(own == null ? null : _ms(own)) : _ms(ms),
  };

  static String _ms(int ms) =>
      ms >= 1000 ? '${_trimmed(ms / 1000)} s' : '$ms ms';

  static String _trimmed(double value) =>
      value == value.roundToDouble() ? '${value.round()}' : '$value';

  static String _khz(int rate) => '${_trimmed(rate / 1000)} kHz';

  Map<OutputSampleFormat, String> _formats(List<OutputSampleFormat> choices) =>
      {
        for (final format in choices)
          format: switch (format) {
            OutputSampleFormat.auto => _auto(),
            OutputSampleFormat.float32 => '32-bit float',
            _ => '${format.bits}-bit PCM',
          },
      };

  Widget _bitDepthRow() => _valueRow(
    icon: Icons.straighten_outlined,
    title: context.l10n.audioInfoBitDepth,
    hint: context.l10n.outputBitDepthHint,
    value: _tuning.usbBits,
    labels: {
      for (final bits in OutputTuning.usbDepths)
        bits: bits == 0 ? _auto() : context.l10n.outputAtLeastBits(bits),
    },
    onChanged: (value) => _tune(_tuning.copyWith(usbBits: value)),
  );

  Widget _usbBufferRow() => _valueRow(
    icon: Icons.hourglass_empty,
    title: context.l10n.outputBuffer,
    hint: context.l10n.outputBufferHint,
    value: _tuning.usbBufferMs,
    labels: _milliseconds(OutputTuning.usbBuffers, 200),
    onChanged: (value) => _tune(_tuning.copyWith(usbBufferMs: value)),
  );

  Widget _maxRateRow() => _valueRow(
    icon: Icons.speed_outlined,
    title: context.l10n.usbMaxSampleRate,
    hint: context.l10n.usbMaxSampleRateHint,
    value: settings.usbMaxSampleRate,
    labels: {
      for (final rate in OutputTuning.computerRates)
        rate: rate == 0 ? _auto() : _khz(rate),
    },
    onChanged: ref.read(settingsProvider.notifier).setUsbMaxSampleRate,
  );

  Widget _filterRow() {
    final l10n = context.l10n;
    return _valueRow(
      icon: Icons.show_chart,
      title: l10n.outputFilter,
      hint: l10n.outputFilterHint,
      value: _tuning.usbGentleFilter,
      labels: {false: l10n.outputFilterSharp, true: l10n.outputFilterGentle},
      hints: {
        false: l10n.outputFilterSharpHint,
        true: l10n.outputFilterGentleHint,
      },
      onChanged: (value) => _tune(_tuning.copyWith(usbGentleFilter: value)),
    );
  }

  Widget _usbQueueRow() => _valueRow(
    icon: Icons.hourglass_empty,
    title: context.l10n.outputBuffer,
    hint: context.l10n.outputBufferHint,
    value: _tuning.usbQueueMs,
    labels: _milliseconds(OutputTuning.usbQueues, 1500),
    onChanged: (value) => _tune(_tuning.copyWith(usbQueueMs: value)),
  );

  Widget _usbTransferRow() => _valueRow(
    icon: Icons.usb,
    title: context.l10n.outputUsbTransfers,
    hint: context.l10n.outputUsbTransfersHint,
    value: _tuning.usbTransferMs,
    labels: _milliseconds(OutputTuning.usbTransfers),
    onChanged: (value) => _tune(_tuning.copyWith(usbTransferMs: value)),
  );

  Widget _sharingRow() {
    final l10n = context.l10n;
    final hints = {
      AAudioSharing.exclusive: l10n.outputSharingExclusiveHint,
      AAudioSharing.shared: l10n.outputSharedHint,
    };
    return _valueRow(
      icon: Icons.lock_outline,
      title: l10n.outputSharing,
      hint: hints[_tuning.aaudioSharing]!,
      value: _tuning.aaudioSharing,
      labels: {
        AAudioSharing.exclusive: l10n.outputExclusive,
        AAudioSharing.shared: l10n.outputShared,
      },
      hints: hints,
      onChanged: (value) => _tune(_tuning.copyWith(aaudioSharing: value)),
    );
  }

  Widget _performanceRow() {
    final l10n = context.l10n;
    return _valueRow(
      icon: Icons.bolt_outlined,
      title: l10n.outputPerformance,
      hint: l10n.outputPerformanceHint,
      value: _tuning.aaudioPerformance,
      labels: {
        AAudioPerformance.lowLatency: l10n.outputPerformanceLow,
        AAudioPerformance.none: l10n.outputPerformanceNone,
        AAudioPerformance.powerSaving: l10n.outputPerformancePower,
      },
      onChanged: (value) => _tune(_tuning.copyWith(aaudioPerformance: value)),
    );
  }

  Widget _aaudioFormatRow() => _valueRow(
    icon: Icons.straighten_outlined,
    title: context.l10n.outputSampleFormat,
    hint: context.l10n.outputAaudioFormatHint,
    value: _tuning.aaudioFormat,
    labels: _formats(OutputSampleFormat.values),
    onChanged: (value) => _tune(_tuning.copyWith(aaudioFormat: value)),
  );

  Widget _burstsRow() => _valueRow(
    icon: Icons.hourglass_empty,
    title: context.l10n.outputBursts,
    hint: context.l10n.outputBurstsHint,
    value: _tuning.aaudioBursts,
    labels: {
      for (final count in OutputTuning.aaudioBurstCounts)
        count: count == 0 ? _auto() : '$count',
    },
    onChanged: (value) => _tune(_tuning.copyWith(aaudioBursts: value)),
  );

  Widget _trackFormatRow() => _valueRow(
    icon: Icons.straighten_outlined,
    title: context.l10n.outputSampleFormat,
    hint: context.l10n.outputTrackFormatHint,
    value: _tuning.trackFormat,
    labels: _formats(OutputTuning.trackFormats),
    hints: {OutputSampleFormat.pcm16: context.l10n.outputFormat16Loss},
    onChanged: (value) => _tune(_tuning.copyWith(trackFormat: value)),
  );

  Widget _trackBufferRow() => _valueRow(
    icon: Icons.hourglass_empty,
    title: context.l10n.outputBuffer,
    hint: context.l10n.outputBufferHint,
    value: _tuning.trackBufferMs,
    labels: _milliseconds(OutputTuning.trackBuffers, 1250),
    onChanged: (value) => _tune(_tuning.copyWith(trackBufferMs: value)),
  );

  Widget _computerRateRow() => _valueRow(
    icon: Icons.speed_outlined,
    title: context.l10n.audioInfoSampleRate,
    hint: context.l10n.outputRateHint,
    value: _tuning.computerRate,
    labels: {
      for (final rate in OutputTuning.computerRates)
        rate: rate == 0 ? _auto() : _khz(rate),
    },
    onChanged: (value) => _tune(_tuning.copyWith(computerRate: value)),
  );

  Widget _filterLengthRow() => _valueRow(
    icon: Icons.show_chart,
    title: context.l10n.outputFilterLength,
    hint: context.l10n.outputFilterLengthHint,
    value: _tuning.computerFilterTaps,
    labels: {
      for (final taps in OutputTuning.computerFilters)
        taps: taps == 0 ? _auto('16') : '$taps',
    },
    onChanged: (value) => _tune(_tuning.copyWith(computerFilterTaps: value)),
  );

  Widget _computerFormatRow() => _valueRow(
    icon: Icons.straighten_outlined,
    title: context.l10n.outputSampleFormat,
    hint: context.l10n.outputComputerFormatHint,
    value: _tuning.computerFormat,
    labels: _formats(OutputTuning.computerFormats),
    hints: {OutputSampleFormat.pcm16: context.l10n.outputFormat16Loss},
    onChanged: (value) => _tune(_tuning.copyWith(computerFormat: value)),
  );

  Widget _computerBufferRow() => _valueRow(
    icon: Icons.hourglass_empty,
    title: context.l10n.outputBuffer,
    hint: context.l10n.outputBufferHint,
    value: _tuning.computerBufferMs,
    labels: _milliseconds(OutputTuning.computerBuffers, 200),
    onChanged: (value) => _tune(_tuning.copyWith(computerBufferMs: value)),
  );

  Widget _deviceBufferRow(String driver) => _valueRow(
    icon: Icons.memory,
    title: context.l10n.outputDeviceBuffer,
    hint: context.l10n.outputDeviceBufferHint(driver),
    value: _tuning.computerDeviceBufferMs,
    labels: _milliseconds(
      OutputTuning.computerDeviceBuffers,
      defaultTargetPlatform == TargetPlatform.linux ? 100 : null,
    ),
    onChanged: (value) =>
        _tune(_tuning.copyWith(computerDeviceBufferMs: value)),
  );
}

/// One way out: its check moves with a tap, and what it does now stands
/// under it in the colour of the choice.
class _OutputChoice extends StatelessWidget {
  const _OutputChoice({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.status,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final String? status;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SettingsDimmed(
      enabled: enabled,
      child: SettingsItem.choice(
        icon: icon,
        iconColor: selected ? theme.colorScheme.primary : null,
        title: title,
        subtitle: subtitle,
        selected: selected,
        footer: status == null ? null : _NowLine(status!),
        onTap: enabled ? onTap : null,
      ),
    );
  }
}

/// What a row is set to or does now, under what it is for.
class _NowLine extends StatelessWidget {
  const _NowLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// What the system says about the output device in use. Nothing here can be
/// changed; it tells which values above make sense.
class _OutputDeviceFacts extends ConsumerStatefulWidget {
  const _OutputDeviceFacts();

  @override
  ConsumerState<_OutputDeviceFacts> createState() => _OutputDeviceFactsState();
}

class _OutputDeviceFactsState extends ConsumerState<_OutputDeviceFacts>
    with WidgetsBindingObserver {
  /// The device of the last visit, so the rows stand from the first frame.
  static AudioRouteInfo? _last;
  AudioRouteInfo? _route = _last;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_read());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_read());
  }

  Future<void> _read() async {
    final route = await readAudioRouteInfo();
    if (!mounted || route == null) return;
    setState(() => _route = _last = route);
  }

  @override
  Widget build(BuildContext context) {
    // A DAC that comes or goes is another device.
    ref.listen(usbOutputProvider, (_, _) => unawaited(_read()));
    if (SettingsPartScope.maybeOf(context)?.only != null) {
      return const SizedBox.shrink();
    }
    final facts = _route == null
        ? const <(String, String)>[]
        : _facts(context.l10n, _route!);
    return SettingsRevealSlot.section(
      visible: facts.isNotEmpty,
      title: context.l10n.outputThisDevice,
      connected: true,
      children: [for (final (title, value) in facts) _factRow(title, value)],
    );
  }

  /// A fact on one line, so the whole list reads as a table.
  Widget _factRow(String title, String value) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    return MergeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.rowPaddingH,
          vertical: 11,
        ),
        child: Row(
          children: [
            Expanded(child: Text(title, style: theme.textTheme.bodyMedium)),
            SizedBox(width: tokens.gapMd),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static List<(String, String)> _facts(
    AppLocalizations l10n,
    AudioRouteInfo route,
  ) {
    String rates(List<int> rates) =>
        '${rates.map((rate) => _OutputPart._trimmed(rate / 1000)).join(', ')} '
        'kHz';
    String yes(bool value) =>
        value ? l10n.audioInfoSupported : l10n.audioInfoNotSupported;
    final device = route.device;
    final buffer = route.bufferMs;
    return [
      if (device != null)
        (
          l10n.audioInfoDevice,
          [
            if (device.type != 'other' || device.name.isEmpty)
              l10n.audioInfoDeviceType(device.type),
            if (device.name.isNotEmpty) device.name,
          ].join(' · '),
        ),
      if (route.mixerSampleRate case final rate?)
        (l10n.audioInfoSystemDefaultRate, _OutputPart._khz(rate)),
      if (buffer != null)
        (
          l10n.audioInfoSystemDefaultBuffer,
          [
            '${buffer.toStringAsFixed(1)} ms',
            if (route.framesPerBuffer case final frames?) '$frames frames',
          ].join(' · '),
        ),
      if (device != null && device.sampleRates.isNotEmpty)
        (l10n.audioInfoDeviceRates, rates(device.sampleRates)),
      if (device != null && (device.bitDepths.isNotEmpty || device.floatOutput))
        (
          l10n.audioInfoDeviceFormats,
          [
            for (final bits in device.bitDepths)
              if (bits != 32 || !device.floatOutput) '$bits-bit',
            if (device.floatOutput) '32-bit float',
          ].join(', '),
        ),
      if (device != null && device.bitPerfectRates.isNotEmpty)
        (
          l10n.outputBitPerfectModes,
          '${device.bitPerfectDepths.join(', ')}-bit · '
              '${rates(device.bitPerfectRates)}',
        ),
      if (route.lowLatency case final supported?)
        (l10n.audioInfoLowLatency, yes(supported)),
      if (route.proAudio case final supported?)
        (l10n.audioInfoProAudio, yes(supported)),
    ];
  }
}
